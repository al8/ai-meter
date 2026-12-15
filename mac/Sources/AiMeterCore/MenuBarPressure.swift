import Foundation

/// The Mac's thermal and memory pressure as the menu bar shows them, after
/// the percent (option B in `docs/mockups/menubar-label.html`): nothing while
/// both are normal, a thermometer from Moderate thermal pressure, a memory
/// chip from Warning memory pressure. Each is tinted with
/// `SystemReading.thermalTint` / `memoryPressureTint` (amber, then red).
public struct MenuBarPressure: Equatable, Sendable {
    /// 0 Nominal … 4 Sleeping, as `SystemMetrics.thermalLevel`.
    public let thermal: Int
    /// 0 Normal, 1 Warning, 2 Critical, as `SystemMetrics.memoryPressure`.
    public let memory: Int

    public init(thermal: Int, memory: Int) {
        self.thermal = thermal
        self.memory = memory
    }

    public init(_ metrics: SystemMetrics) {
        self.init(thermal: metrics.thermalLevel, memory: metrics.memoryPressure)
    }

    public static let normal = MenuBarPressure(thermal: 0, memory: 0)

    /// Whether the menu bar shows anything besides the percent.
    public var isRaised: Bool { thermalSymbol != nil || memorySymbol != nil }

    /// SF Symbol for thermal pressure: fuller from Heavy. Nil at Nominal.
    public var thermalSymbol: String? {
        switch thermal {
        case ...0: nil
        case 1: "thermometer.medium"
        default: "thermometer.high"
        }
    }

    /// SF Symbol for memory pressure: filled at Critical. Nil at Normal.
    public var memorySymbol: String? {
        switch memory {
        case ...0: nil
        case 1: "memorychip"
        default: "memorychip.fill"
        }
    }

    /// For VoiceOver: "Thermal pressure Heavy, memory pressure Warning".
    /// Empty when nothing is raised.
    public var spokenDescription: String {
        var parts: [String] = []
        if thermalSymbol != nil { parts.append("thermal pressure \(SystemReading.thermalName(thermal))") }
        if memorySymbol != nil { parts.append("memory pressure \(SystemReading.memoryPressureName(memory))") }
        guard let first = parts.first else { return "" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }
}
