import CoreBluetooth
import Foundation
import Observation

/// The Bluetooth LE link to an AgyMeter display (docs/protocol.md). Finds the
/// display by its service, connects, and writes each message handed to
/// `send`. It keeps the newest message in each slot (a source's readings,
/// the screen brightness) and writes them
/// again whenever the link comes back, so a display that was out of range
/// catches up on every screen.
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
        /// Found one; connecting or waiting for it to come into range.
        case connecting(name: String)
        case connected(name: String)
    }

    public static let serviceUUID = CBUUID(string: "6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701")
    public static let readingUUID = CBUUID(string: "6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701")

    public private(set) var state: State = .idle
    /// When a message last reached the display.
    public private(set) var lastSent: Date?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var reading: CBCharacteristic?
    /// The newest message per slot.
    @ObservationIgnored private var newest: [String: Data] = [:]

    /// The display connected to last, tried first next time.
    @ObservationIgnored private let rememberedKey = "displayIdentifier"
    private var remembered: UUID? {
        get { UserDefaults.standard.string(forKey: rememberedKey).flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: rememberedKey) }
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
        write(slot)
    }

    /// Writes the newest message of `slot`, or of every slot.
    private func write(_ slot: String? = nil) {
        guard let peripheral, let reading, peripheral.state == .connected else { return }
        let keys = slot.map { [$0] } ?? newest.keys.sorted()
        for key in keys {
            if let data = newest[key] { peripheral.writeValue(data, for: reading, type: .withResponse) }
        }
    }

    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        state = .connecting(name: p.name ?? "AgyMeter")
        // A pending connection doesn't time out: it completes when the
        // display is in range.
        central?.connect(p)
    }

    private func search() {
        guard let central, central.state == .poweredOn else { return }
        // A display connected before reconnects without a scan.
        if let id = remembered, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
            return
        }
        state = .searching
        central.scanForPeripherals(withServices: [Self.serviceUUID])
    }

    private func reset() {
        peripheral = nil
        reading = nil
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
        central.stopScan()
        connect(peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        remembered = peripheral.identifier
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        reset()
        search()
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
    ) {
        reading = nil
        // Wait for it to come back.
        connect(peripheral)
    }
}

extension DisplayLink: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            // Not an AgyMeter after all (a remembered id reused?): forget it.
            remembered = nil
            central?.cancelPeripheralConnection(peripheral)
            reset()
            search()
            return
        }
        peripheral.discoverCharacteristics([Self.readingUUID], for: service)
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
    ) {
        guard let c = service.characteristics?.first(where: { $0.uuid == Self.readingUUID }) else { return }
        reading = c
        state = .connected(name: peripheral.name ?? "AgyMeter")
        write()
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        if error == nil { lastSent = Date() }
    }
}
