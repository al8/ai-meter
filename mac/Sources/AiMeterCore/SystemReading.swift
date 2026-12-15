import Foundation

/// The CPU and Memory display rules: names, tints, the Swap I/O format and
/// log scale, and the 2-minute history. They exist twice, here and in
/// `firmware/src/system.cpp`; keep the two in step.
public enum SystemReading {
    public enum Tint: Equatable, Sendable { case green, blue, amber, red }

    /// Samples kept for the sparklines: one a second for 2 minutes.
    public static let historyLength = 120

    /// 0 Nominal … 3 Trapping, 4 and above Sleeping.
    public static func thermalName(_ level: Int) -> String {
        switch level {
        case ...0: "Nominal"
        case 1: "Moderate"
        case 2: "Heavy"
        case 3: "Trapping"
        default: "Sleeping"
        }
    }

    /// 0 Normal, 1 Warning, 2 and above Critical.
    public static func memoryPressureName(_ level: Int) -> String {
        switch level {
        case ...0: "Normal"
        case 1: "Warning"
        default: "Critical"
        }
    }

    /// Red when thermal pressure is Heavy or worse; amber when it's Moderate
    /// or the CPU is at least 80% busy; blue from 50%; green below that.
    public static func cpuTint(cpu: Int, thermal: Int) -> Tint {
        if thermal >= 2 { return .red }
        if thermal == 1 || cpu >= 80 { return .amber }
        if cpu >= 50 { return .blue }
        return .green
    }

    public static func thermalTint(_ thermal: Int) -> Tint {
        thermal >= 2 ? .red : (thermal == 1 ? .amber : .green)
    }

    public static func memoryPressureTint(_ pressure: Int) -> Tint {
        pressure >= 2 ? .red : (pressure == 1 ? .amber : .green)
    }

    /// Swap I/O in tenths of MB/s, rounded and clamped like the wire format.
    static func swapTenths(_ megabytesPerSec: Double) -> Int {
        DevicePayload.tenths(megabytesPerSec)
    }

    /// "0 MB/s", "4.2 MB/s" under 10 MB/s, "164 MB/s" from 10 up.
    public static func swapIO(_ megabytesPerSec: Double) -> String {
        let t = swapTenths(megabytesPerSec)
        if t == 0 { return "0 MB/s" }
        if t < 100 { return "\(t / 10).\(t % 10) MB/s" }
        return "\((t + 5) / 10) MB/s"
    }

    /// Swap I/O on a log scale, 0…100, for the sparkline: 0 → 0,
    /// 1 MB/s → 12, 10 MB/s → 43, 64 MB/s → 75, 256 MB/s and up → 100.
    /// Any activity shows as at least 1.
    public static func swapIOPercent(_ megabytesPerSec: Double) -> Int {
        let t = swapTenths(megabytesPerSec)
        if t == 0 { return 0 }
        let norm = log2(Double(t) / 10 + 1) / log2(257)
        if norm <= 0 { return 0 }
        if norm >= 1 { return 100 }
        return min(max(Int(norm * 100 + 0.5), 1), 100)
    }
}

/// The last 2 minutes of CPU % and log-scaled Swap I/O (both 0…100),
/// oldest first, for the sparklines.
public struct SystemHistory: Equatable, Sendable {
    public private(set) var cpu: [Int] = []
    public private(set) var swapIO: [Int] = []
    public let capacity: Int

    public init(capacity: Int = SystemReading.historyLength) {
        self.capacity = max(capacity, 1)
    }

    public mutating func push(_ m: SystemMetrics) {
        cpu.append(min(max(m.cpuPercent, 0), 100))
        swapIO.append(SystemReading.swapIOPercent(m.swapIOMegabytesPerSec))
        if cpu.count > capacity {
            cpu.removeFirst(cpu.count - capacity)
            swapIO.removeFirst(swapIO.count - capacity)
        }
    }
}
