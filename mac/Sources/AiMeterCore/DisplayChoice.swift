import Foundation

/// An AiMeter display heard nearby, as it advertises itself (docs/protocol.md).
public struct FoundDisplay: Equatable, Sendable, Identifiable {
    public enum Pairing: Equatable, Sendable {
        case unpaired
        /// Paired with a Mac, this one or another; it refuses the rest.
        case paired
        /// Unpaired, and someone is holding its + button to pair it.
        case asking
    }

    public let id: UUID
    public var name: String
    public var pairing: Pairing

    public init(id: UUID, name: String, pairing: Pairing) {
        self.id = id
        self.name = name
        self.pairing = pairing
    }

    /// The state in an advertisement's manufacturer data: the company ID
    /// 0xFFFF, then a byte. Firmware from before pairing sends none.
    public static func pairing(fromManufacturerData data: Data?) -> Pairing {
        guard let bytes = data.map([UInt8].init), bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xFF else {
            return .unpaired
        }
        switch bytes[2] {
        case 1: return .paired
        case 2: return .asking
        default: return .unpaired
        }
    }
}

/// Which of the displays nearby an unpaired Mac should connect to.
public enum DisplayChoice: Equatable, Sendable {
    /// None heard yet.
    case none
    case connect(FoundDisplay)
    /// Several could be the one: ask.
    case choose([FoundDisplay])
    /// All are paired with other Macs.
    case allTaken

    /// The one whose + is held, else the only unpaired one.
    public static func among(_ found: [FoundDisplay]) -> DisplayChoice {
        let asking = found.filter { $0.pairing == .asking }
        let free = asking.isEmpty ? found.filter { $0.pairing == .unpaired } : asking
        if free.count == 1 { return .connect(free[0]) }
        if free.isEmpty { return found.isEmpty ? .none : .allTaken }
        return .choose(free.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) })
    }
}
