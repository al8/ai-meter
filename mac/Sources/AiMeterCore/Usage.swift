import Foundation

/// The rolling window a quota bucket refills over.
public enum QuotaWindow: Sendable, Equatable {
    case fiveHour
    case weekly
    /// A window of another known length, in minutes (Codex's Free plan has
    /// a 30-day one).
    case minutes(Int)
    case other(String)

    init(raw: String?) {
        switch raw?.lowercased() {
        case "5h": self = .fiveHour
        case "weekly": self = .weekly
        default: self = .other(raw ?? "")
        }
    }

    /// The window for a length in minutes: 300 is the 5-hour window and
    /// 10080 the weekly one, so they're shown as such.
    public init(minutes: Int) {
        switch minutes {
        case 300: self = .fiveHour
        case 10080: self = .weekly
        default: self = .minutes(minutes)
        }
    }

    /// Length of the window, when known. Pace math needs it.
    public var length: TimeInterval? {
        switch self {
        case .fiveHour: 5 * 3600
        case .weekly: 7 * 86400
        case .minutes(let m): m > 0 ? TimeInterval(m) * 60 : nil
        case .other: nil
        }
    }

    public var label: String {
        switch self {
        case .fiveHour: "5-hour"
        case .weekly: "Weekly"
        case .minutes(let m):
            if m > 0, m % 1440 == 0 { "\(m / 1440)-day" }
            else if m > 0, m % 60 == 0 { "\(m / 60)-hour" }
            else { "\(m)-minute" }
        case .other(let raw): raw.isEmpty ? "Limit" : raw
        }
    }
}

/// How usage in a window compares with the time elapsed in it.
public enum Pace: Sendable, Equatable {
    /// The window hasn't started: nothing used since the last reset.
    case notStarted
    /// Used no faster than time is passing (within a small margin).
    case onPace
    /// Using quota faster than the window elapses.
    case ahead
    /// Nothing left until the reset.
    case exhausted
    /// Some quota used but no reset time, so pace can't be judged.
    case unknown
}

/// One limit: a share of quota that refills when its window resets.
public struct Bucket: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let window: QuotaWindow
    /// Share left, 0...1.
    public let remaining: Double
    /// When the bucket refills in full. `nil` while the window hasn't started.
    public let resetsAt: Date?

    public init(id: String, name: String, window: QuotaWindow, remaining: Double, resetsAt: Date?) {
        self.id = id
        self.name = name
        self.window = window
        self.remaining = min(max(remaining, 0), 1)
        self.resetsAt = resetsAt
    }

    public var used: Double { 1 - remaining }

    /// The bucket as it stands at `now`. A reading whose reset has already
    /// passed is stale: the bucket refilled, so it reads full and not started
    /// until the next poll says otherwise.
    public func current(at now: Date) -> Bucket {
        guard let resetsAt, resetsAt <= now else { return self }
        return Bucket(id: id, name: name, window: window, remaining: 1, resetsAt: nil)
    }

    /// Share of the window that has elapsed at `now`, 0...1.
    public func elapsedFraction(at now: Date) -> Double? {
        guard let resetsAt, let length = window.length else { return nil }
        let left = resetsAt.timeIntervalSince(now)
        return min(max(1 - left / length, 0), 1)
    }

    /// Margin before usage counts as ahead of pace, so a bucket isn't flagged
    /// for a few points of noise early in a window.
    public static let paceMargin = 0.05

    public func pace(at now: Date) -> Pace {
        let b = current(at: now)
        if b.remaining <= 0 { return .exhausted }
        guard let elapsed = b.elapsedFraction(at: now) else {
            return b.remaining >= 1 ? .notStarted : .unknown
        }
        return b.used > elapsed + Self.paceMargin ? .ahead : .onPace
    }
}

/// Models that share one set of limits.
public struct QuotaGroup: Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let models: [String]
    public let buckets: [Bucket]

    public init(name: String, models: [String], buckets: [Bucket]) {
        self.name = name
        self.models = models
        self.buckets = buckets
    }

    /// "Gemini Models" → "Gemini", "Claude and GPT models" → "Claude/GPT".
    public var shortName: String {
        var s = name.trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasSuffix(" models") { s = String(s.dropLast(" models".count)) }
        return s.replacingOccurrences(of: " and ", with: "/")
    }

    /// Shortest window first, with any of unknown length last. The first is
    /// blue while healthy and the rest are green, whatever their lengths.
    public var shortestFirst: [Bucket] {
        buckets.sorted { ($0.window.length ?? .infinity) < ($1.window.length ?? .infinity) }
    }

    public var fiveHour: Bucket? { buckets.first { $0.window == .fiveHour } }
    public var weekly: Bucket? { buckets.first { $0.window == .weekly } }
}

public struct UsageReport: Sendable, Equatable {
    public let groups: [QuotaGroup]
    public let fetchedAt: Date

    public init(groups: [QuotaGroup], fetchedAt: Date) {
        self.groups = groups
        self.fetchedAt = fetchedAt
    }
}
