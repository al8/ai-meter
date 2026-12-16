import Foundation

/// The JSON the Mac writes to the display over Bluetooth LE, version 1 of
/// docs/protocol.md:
///
/// ```text
/// {"c":54000,"g":[{"b":[{"r":912,"t":192,"w":300},…],"n":"Gemini"},…],"h":12,"v":1}
/// {"c":54000,"e":"agy usage timed out","h":12,"v":1}
/// {"c":54000,"h":12,"s":"codex","v":1,"x":1}
/// {"v":1,"x":1}
/// {"l":562,"v":1}
/// {"c":54000,"h":12,"m":{"cp":26,"cpu":82,"io":142,"mp":1,"pct":86,"sw":54,"th":1,"tot":360,"u":308},"v":1}
/// ```
///
/// `c` and `h` set the display's clock; both are optional. `s` says which
/// provider's screen the message is for (`"s":"claude"`); left out for
/// Antigravity, the display's default.
public enum DevicePayload {
    public static let version = 1
    /// The display ignores longer writes.
    public static let maxBytes = 240
    public static let maxGroups = 4
    public static let maxBucketsPerGroup = 2
    public static let maxNameBytes = 23
    public static let maxErrorBytes = 60

    /// A reading as it stands at `now`: limits whose reset has passed are
    /// sent full and not started. Groups past `maxGroups`, or that would push
    /// the write past `maxBytes`, are left off the end.
    public static func reading(_ report: UsageReport, at now: Date, clock: DeviceClock? = nil,
                               source: String? = nil) -> Data {
        var groups = report.groups.prefix(maxGroups).map { group in
            WireGroup(
                n: truncated(group.shortName, toBytes: maxNameBytes),
                b: group.buckets.prefix(maxBucketsPerGroup).map { wireBucket($0.current(at: now), now: now) }
            )
        }
        while true {
            let data = encode(WireReading(v: version, g: groups, c: clock?.secondsSinceMidnight,
                                          h: clock?.hourCycle, s: source))
            if data.count <= maxBytes || groups.isEmpty { return data }
            groups.removeLast()
        }
    }

    /// A failed refresh: the display shows `--` and this message.
    public static func failure(_ message: String, clock: DeviceClock? = nil, source: String? = nil) -> Data {
        encode(WireFailure(v: version, e: truncated(message, toBytes: maxErrorBytes),
                           c: clock?.secondsSinceMidnight, h: clock?.hourCycle, s: source))
    }

    /// The source isn't set up on the Mac (its tool is missing, or Claude
    /// Code isn't signed in): the display hides its screen until a reading or
    /// failure comes again. `source` nil is Antigravity, as in a reading.
    public static func absent(source: String?, clock: DeviceClock? = nil) -> Data {
        encode(WireAbsent(v: version, x: 1, s: source, c: clock?.secondsSinceMidnight, h: clock?.hourCycle))
    }

    /// The Mac screen's brightness, 0...1, for a display set to follow it.
    public static func brightness(_ level: Double) -> Data {
        encode(WireBrightness(v: version, l: brightnessThousandths(level)))
    }

    /// Mac system metrics (CPU, thermal pressure, memory pressure, swap I/O).
    public static func system(_ metrics: SystemMetrics, clock: DeviceClock? = nil) -> Data {
        encode(WireSystem(
            v: version,
            m: WireSystemMetrics(
                cpu: clamp(metrics.cpuPercent, 0...100),
                th: clamp(metrics.thermalLevel, 0...4),
                mp: clamp(metrics.memoryPressure, 0...2),
                io: tenths(metrics.swapIOMegabytesPerSec),
                u: tenths(metrics.memoryUsedGB),
                tot: tenths(metrics.memoryTotalGB),
                pct: clamp(metrics.memoryPercent, 0...100),
                sw: tenths(metrics.swapUsedGB),
                cp: clamp(metrics.compressedPercent, 0...100)
            ),
            c: clock?.secondsSinceMidnight,
            h: clock?.hourCycle
        ))
    }

    static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    static func tenths(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return clamp(Int((value * 10).rounded()), 0...65535)
    }

    static func brightnessThousandths(_ level: Double) -> Int {
        Int((min(max(level, 0), 1) * 1000).rounded())
    }

    static func wireBucket(_ b: Bucket, now: Date) -> WireBucket {
        let minutesLeft: Int
        if let resetsAt = b.resetsAt {
            // Rounded up: with 30 s to go the limit hasn't reset yet.
            minutesLeft = max(1, Int((resetsAt.timeIntervalSince(now) / 60).rounded(.up)))
        } else {
            minutesLeft = -1
        }
        return WireBucket(
            w: Int((b.window.length ?? 0) / 60),
            r: Int((b.remaining * 1000 + 1e-9).rounded(.down)),
            t: minutesLeft
        )
    }

    /// Cut to at most `limit` bytes of UTF-8 without splitting a character.
    static func truncated(_ s: String, toBytes limit: Int) -> String {
        var out = ""
        var bytes = 0
        for ch in s {
            let n = String(ch).utf8.count
            if bytes + n > limit { break }
            out.append(ch)
            bytes += n
        }
        return out
    }

    private static func encode(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        // Sorted keys keep the output stable; unescaped slashes keep
        // "Claude/GPT" from costing an extra byte.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)) ?? Data()
    }

    // Optional fields are left out when nil.
    struct WireReading: Encodable { let v: Int; let g: [WireGroup]; let c: Int?; let h: Int?; let s: String? }
    struct WireGroup: Encodable { let n: String; let b: [WireBucket] }
    struct WireBucket: Encodable, Equatable { let w: Int; let r: Int; let t: Int }
    struct WireBrightness: Encodable { let v: Int; let l: Int }
    struct WireAbsent: Encodable { let v: Int; let x: Int; let s: String?; let c: Int?; let h: Int? }
    struct WireFailure: Encodable { let v: Int; let e: String; let c: Int?; let h: Int?; let s: String? }
    struct WireSystem: Encodable { let v: Int; let m: WireSystemMetrics; let c: Int?; let h: Int? }
    struct WireSystemMetrics: Encodable {
        let cpu: Int; let th: Int; let mp: Int; let io: Int
        let u: Int; let tot: Int; let pct: Int; let sw: Int; let cp: Int
    }
}

/// A point-in-time snapshot of Mac CPU, thermal, and memory metrics for the
/// display's system screen (docs/protocol.md).
public struct SystemMetrics: Equatable, Sendable {
    public let cpuPercent: Int
    public let thermalLevel: Int
    public let memoryPressure: Int
    public let swapIOMegabytesPerSec: Double
    public let memoryUsedGB: Double
    public let memoryTotalGB: Double
    public let memoryPercent: Int
    public let swapUsedGB: Double
    public let compressedPercent: Int
    /// The parts of `memoryUsedGB`, for the Memory tooltip: app memory,
    /// wired (kept by the OS) and compressed. Not sent to the display.
    public let appMemoryGB: Double
    public let wiredGB: Double
    public let compressedGB: Double

    public init(
        cpuPercent: Int,
        thermalLevel: Int,
        memoryPressure: Int,
        swapIOMegabytesPerSec: Double,
        memoryUsedGB: Double,
        memoryTotalGB: Double,
        memoryPercent: Int,
        swapUsedGB: Double,
        compressedPercent: Int,
        appMemoryGB: Double = 0,
        wiredGB: Double = 0,
        compressedGB: Double = 0
    ) {
        self.cpuPercent = cpuPercent
        self.thermalLevel = thermalLevel
        self.memoryPressure = memoryPressure
        self.swapIOMegabytesPerSec = swapIOMegabytesPerSec
        self.memoryUsedGB = memoryUsedGB
        self.memoryTotalGB = memoryTotalGB
        self.memoryPercent = memoryPercent
        self.swapUsedGB = swapUsedGB
        self.compressedPercent = compressedPercent
        self.appMemoryGB = appMemoryGB
        self.wiredGB = wiredGB
        self.compressedGB = compressedGB
    }
}

/// The local time for the display's clock: seconds since midnight, and
/// whether the user reads the time on a 12- or 24-hour clock.
public struct DeviceClock: Equatable, Sendable {
    public let secondsSinceMidnight: Int
    /// 12 or 24.
    public let hourCycle: Int

    public init(secondsSinceMidnight: Int, hourCycle: Int) {
        self.secondsSinceMidnight = secondsSinceMidnight
        self.hourCycle = hourCycle
    }

    /// The clock at `date` in `timeZone`, on the hour cycle `locale` uses.
    public static func at(_ date: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> DeviceClock {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        // "j" is the locale's preferred hour format; an "a" (AM/PM) in it
        // means a 12-hour clock.
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "H"
        return DeviceClock(
            secondsSinceMidnight: (c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0),
            hourCycle: format.contains("a") ? 12 : 24
        )
    }
}
