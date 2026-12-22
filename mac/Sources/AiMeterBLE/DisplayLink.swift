import AiMeterCore
import CoreBluetooth
import Foundation
import Observation

/// The Bluetooth LE link to an AiMeter display (docs/protocol.md). Finds the
/// display by its service, connects, and writes each message handed to
/// `send`. It keeps the newest message in each slot (a source's readings,
/// the screen brightness) and writes them
/// again whenever the link comes back, so a display that was out of range
/// catches up on every screen.
///
/// The display only takes writes from a Mac paired with it, by a code it
/// shows. The first write makes macOS ask for that code; until it's accepted
/// nothing else is written. After that the link is encrypted, and this Mac
/// goes back to the same display and no other.
@MainActor @Observable
public final class DisplayLink: NSObject {
    public enum State: Equatable, Sendable {
        /// `start()` hasn't been called.
        case idle
        case bluetoothOff
        /// The app isn't allowed to use Bluetooth (System Settings › Privacy
        /// & Security › Bluetooth).
        case unauthorized
        case unsupported
        /// Looking for a display.
        case searching
        /// Several unpaired displays are nearby: `choose` one.
        case choosing([FoundDisplay])
        /// Every display nearby is paired with another Mac.
        case allTaken
        /// Found one; connecting or waiting for it to come into range.
        case connecting(name: String)
        /// macOS is asking for the code on the display.
        case pairing(name: String)
        /// Pairing was cancelled or refused. `forgotten`: the display no
        /// longer knows this Mac, but macOS still has the old pairing.
        case notPaired(name: String, forgotten: Bool)
        case connected(name: String)
    }

    public static let serviceUUID = CBUUID(string: "6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701")
    public static let readingUUID = CBUUID(string: "6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701")
    public static let versionUUID = CBUUID(string: "6a7c0003-5b1e-4d2a-9c3f-a6e1d0b4c701")

    public private(set) var state: State = .idle
    /// How many old pairings with the connected display macOS still lists, as
    /// of the last `checkOldPairings`.
    public private(set) var oldPairings = 0
    /// The connected display's firmware version; nil until read, and for
    /// firmware too old to say.
    public private(set) var firmwareVersion: FirmwareVersion?
    /// When a message last reached the display.
    public private(set) var lastSent: Date?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var reading: CBCharacteristic?
    @ObservationIgnored private var version: CBCharacteristic?
    /// The newest message per slot.
    @ObservationIgnored private var newest: [String: Data] = [:]
    /// The display accepted a write on this connection.
    @ObservationIgnored private var trusted = false
    /// The first write is on its way, and may be waiting for the code.
    @ObservationIgnored private var probing = false
    /// The displays heard while looking for one, and when each last was.
    @ObservationIgnored private var found: [UUID: (display: FoundDisplay, peripheral: CBPeripheral, heard: Date)] = [:]
    /// When the first of them was heard.
    @ObservationIgnored private var firstHeard: Date?

    /// How long to listen for other displays before choosing one.
    private static let settle: TimeInterval = 3
    /// A display not heard for this long isn't nearby any more.
    private static let foundFor: TimeInterval = 15

    /// The display this Mac belongs to, once `isPaired`.
    @ObservationIgnored private let rememberedKey = "displayIdentifier"
    private var remembered: UUID? {
        get { UserDefaults.standard.string(forKey: rememberedKey).flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: rememberedKey) }
    }

    /// Whether `remembered` has accepted this Mac. Then no other display is
    /// looked for until `pairAgain`.
    @ObservationIgnored private let pairedKey = "displayPaired"
    private var isPaired: Bool {
        get { UserDefaults.standard.bool(forKey: pairedKey) }
        set { UserDefaults.standard.set(newValue, forKey: pairedKey) }
    }

    /// Starts Bluetooth. The first time, macOS asks the user to allow it.
    public func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    /// Writes `data` now if connected, else as soon as the link is up. A
    /// newer message in the same `slot` replaces one not yet written, and
    /// each slot's newest is written again whenever the link comes back.
    public func send(_ data: Data, slot: String) {
        newest[slot] = data
        if trusted { write(slot) } else { probe() }
    }

    /// Connects to one of the displays in `.choosing`.
    public func choose(_ display: FoundDisplay) {
        guard let p = found[display.id]?.peripheral else { return }
        connect(p)
    }

    /// Looks for old pairings the user could remove. An app can't.
    public func checkOldPairings() async {
        guard case .connected(let name) = state else { oldPairings = 0; return }
        let count = await OldPairings.count(of: name)
        // If the display went away meanwhile, its own entry may be counted.
        oldPairings = state == .connected(name: name) ? count : 0
    }

    /// Forgets the display and looks for one to pair with.
    public func pairAgain() {
        remembered = nil
        isPaired = false
        hangUp()
        search()
    }

    /// Writes the newest message of `slot`, or of every slot.
    private func write(_ slot: String? = nil) {
        guard trusted, let peripheral, let reading, peripheral.state == .connected else { return }
        let keys = slot.map { [$0] } ?? newest.keys.sorted()
        for key in keys {
            if let data = newest[key] { peripheral.writeValue(data, for: reading, type: .withResponse) }
        }
    }

    /// Writes one message, to have the display ask for encryption, and macOS
    /// for the code if they aren't paired.
    private func probe() {
        guard !trusted, !probing, let peripheral, let reading, peripheral.state == .connected,
              let data = newest.values.first else { return }
        probing = true
        if !isPaired { state = .pairing(name: Self.name(of: peripheral)) }
        peripheral.writeValue(data, for: reading, type: .withResponse)
    }

    private func readVersion() {
        if let peripheral, let version { peripheral.readValue(for: version) }
    }

    private static func name(of p: CBPeripheral) -> String { p.name ?? "AiMeter" }

    private func connect(_ p: CBPeripheral) {
        stopLooking()
        peripheral = p
        p.delegate = self
        state = .connecting(name: Self.name(of: p))
        // A pending connection doesn't time out: it completes when the
        // display is in range.
        central?.connect(p)
    }

    private func search() {
        guard let central, central.state == .poweredOn else { return }
        // The display it's paired with reconnects without a scan.
        if isPaired, let id = remembered, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
            return
        }
        state = .searching
        look()
    }

    /// Listens for displays. Duplicates too: one's state can change.
    private func look() {
        found = [:]
        firstHeard = nil
        central?.scanForPeripherals(withServices: [Self.serviceUUID],
                                    options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func stopLooking() {
        if central?.state == .poweredOn { central?.stopScan() }
        found = [:]
        firstHeard = nil
    }

    /// Picks a display from those heard, or shows why it can't.
    private func decide(now: Date = Date()) {
        found = found.filter { now.timeIntervalSince($0.value.heard) < Self.foundFor }
        let choice = DisplayChoice.among(found.values.map(\.display))
        if case .connect(let display) = choice, display.pairing == .asking {
            choose(display)
            return
        }
        // After a refusal, wait for its + or `pairAgain`: connecting again
        // would bring macOS's dialog straight back.
        if case .notPaired = state { return }
        guard let firstHeard, now.timeIntervalSince(firstHeard) >= Self.settle else { return }
        let next: State
        switch choice {
        case .none: next = .searching
        case .connect(let display): choose(display); return
        case .choose(let displays): next = .choosing(displays)
        case .allTaken: next = .allTaken
        }
        if next != state { state = next }
    }

    /// Stops trying this display until it asks or the user does. Not
    /// remembered either: once unpaired, it comes back with a new address.
    private func giveUp(on p: CBPeripheral, forgotten: Bool) {
        remembered = nil
        isPaired = false
        hangUp()
        state = .notPaired(name: Self.name(of: p), forgotten: forgotten)
        look()
    }

    private func hangUp() {
        if let peripheral, central?.state == .poweredOn { central?.cancelPeripheralConnection(peripheral) }
        reset()
    }

    private func reset() {
        peripheral = nil
        endLink()
    }

    private func endLink() {
        reading = nil
        version = nil
        firmwareVersion = nil
        trusted = false
        probing = false
    }

    /// The display has dropped its half of the pairing.
    private static func isForgotten(_ error: Error?) -> Bool {
        (error as? CBError)?.code == .peerRemovedPairingInformation
    }
}

// CoreBluetooth calls these on the main queue (see `start`), so they run on
// the main actor; @preconcurrency has Swift check that at run time.
extension DisplayLink: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: search()
        case .poweredOff: reset(); state = .bluetoothOff
        case .unauthorized: reset(); state = .unauthorized
        case .unsupported: reset(); state = .unsupported
        default: break
        }
    }

    public func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard self.peripheral == nil else { return }
        let now = Date()
        let id = peripheral.identifier
        found[id] = (
            FoundDisplay(
                id: id,
                // The name comes in a second packet, not always with this one.
                name: advertisementData[CBAdvertisementDataLocalNameKey] as? String
                    ?? found[id]?.display.name ?? Self.name(of: peripheral),
                pairing: FoundDisplay.pairing(
                    fromManufacturerData: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)
            ), peripheral, now)
        if firstHeard == nil { firstHeard = now }
        decide(now: now)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        guard peripheral === self.peripheral else { return }
        if Self.isForgotten(error) { giveUp(on: peripheral, forgotten: true); return }
        reset()
        search()
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
    ) {
        guard peripheral === self.peripheral else { return }
        let refused = probing && !isPaired
        // The display only hangs up on its own Mac when it's unpaired there
        // (+ held). Out of range, off or restarting, the link times out.
        let unpaired = trusted && (error as? CBError)?.code == .peripheralDisconnected
        endLink()
        if Self.isForgotten(error) || refused || unpaired {
            giveUp(on: peripheral, forgotten: Self.isForgotten(error))
        } else {
            // Wait for it to come back.
            connect(peripheral)
        }
    }
}

extension DisplayLink: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral, peripheral.state == .connected else { return }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            // Not an AiMeter after all (a remembered id reused?). One this
            // Mac is paired with isn't swapped for another by itself.
            if isPaired {
                giveUp(on: peripheral, forgotten: false)
            } else {
                pairAgain()
            }
            return
        }
        peripheral.discoverCharacteristics([Self.readingUUID, Self.versionUUID], for: service)
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
    ) {
        guard peripheral === self.peripheral,
              let c = service.characteristics?.first(where: { $0.uuid == Self.readingUUID }) else { return }
        reading = c
        version = service.characteristics?.first(where: { $0.uuid == Self.versionUUID })
        if trusted {
            // Found again after the display said they changed.
            write()
            readVersion()
        } else {
            probe()
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        guard peripheral === self.peripheral else { return }
        if let error {
            // Refused: the code was wrong, or its dialog cancelled. While
            // the link is dropping, didDisconnectPeripheral decides.
            let code = (error as? CBATTError)?.code
            if code == .insufficientAuthentication || code == .insufficientEncryption {
                giveUp(on: peripheral, forgotten: false)
            }
            return
        }
        lastSent = Date()
        guard !trusted else { return }
        probing = false
        trusted = true
        remembered = peripheral.identifier
        isPaired = true
        state = .connected(name: Self.name(of: peripheral))
        write()
        readVersion()
    }

    /// The display's characteristics changed (new firmware): find them again.
    public func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral === self.peripheral, invalidatedServices.contains(where: { $0.uuid == Self.serviceUUID })
        else { return }
        reading = nil
        version = nil
        firmwareVersion = nil
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        guard peripheral === self.peripheral, characteristic.uuid == Self.versionUUID, error == nil else { return }
        firmwareVersion = FirmwareVersion(characteristic.value)
    }
}
