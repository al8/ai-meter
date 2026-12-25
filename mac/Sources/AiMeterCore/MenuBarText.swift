import Foundation

extension UsageReport {
    /// The group the menu bar and the display show: Gemini, or the first if
    /// none is named so.
    public var mainGroup: QuotaGroup? {
        groups.first { $0.name.localizedCaseInsensitiveContains("gemini") } ?? groups.first
    }
}

/// The menu bar's number and its tooltip.
public struct MenuBarReading: Sendable, Equatable {
    /// "41%", "…", "?%" or "–".
    public let text: String
    /// Which limit the number is, and why it was picked.
    public let tooltip: String
    /// The limit the number is for; nil when `text` isn't a percent.
    public let limit: Limit?

    public struct Limit: Sendable, Equatable {
        /// The `MenuBarText.Source`'s name.
        public let sourceName: String
        public let group: QuotaGroup
        public let window: QuotaWindow
    }

    init(text: String, tooltip: String, limit: Limit? = nil) {
        self.text = text
        self.tooltip = tooltip
        self.limit = limit
    }
}

/// Picks the limit the menu bar shows: the one closest to being used up
/// (docs/mockups/menubar-label.html, "Which percent").
///
/// Only windows under 24 hours count (the 5-hour limits), one per source
/// from its main group (Gemini for Antigravity). Of those:
/// 1. one used up (0% left) wins;
/// 2. else the one on course to run out before it resets, soonest first:
///    its rate is the share used ÷ the time since its window started, and it
///    runs out at now + share left ÷ rate;
/// 3. else the one that resets soonest;
/// 4. else (no window started) the first.
/// With no window under 24 hours anywhere (only Codex's Free plan, 30 days),
/// the shortest windows there are take part, by the same rules.
///
/// A source not set up (no reading, and an error that offers Retry) is left
/// out. A failed refresh keeps the source in with its last reading, and the
/// tooltip says so. Ties go to the earlier source (Antigravity, Claude Code,
/// Codex).
public enum MenuBarText {
    public struct Source: Sendable {
        public let name: String
        public let report: UsageReport?
        public let error: UsageError?

        public init(name: String, report: UsageReport?, error: UsageError?) {
            self.name = name
            self.report = report
            self.error = error
        }

        /// Not set up on this Mac: never read, and missing a tool or sign-in.
        var isMissing: Bool { report == nil && error?.offersRetry == true }
    }

    /// Windows shorter than this take part (the 5-hour limits).
    static let shortWindow: TimeInterval = 24 * 3600

    public static func reading(for sources: [Source], at now: Date,
                               time: (Date) -> String = clockTime) -> MenuBarReading {
        let setUp = sources.filter { !$0.isMissing }
        guard !setUp.isEmpty else {
            return MenuBarReading(text: "–", tooltip: "None of Antigravity, Claude Code or Codex is set up on this Mac.")
        }
        let failures = setUp.compactMap { source -> String? in
            guard let error = source.error else { return nil }
            return source.report == nil
                ? "\(source.name) couldn't refresh: \(error.summary)."
                : "\(source.name) couldn't refresh (\(error.summary)); using its last reading."
        }
        let notes = failures.map { "\n" + $0 }.joined()

        // Each source's limit: its shortest window under 24 hours, or else
        // its shortest window of all.
        struct Limit { let title: String; let source: String; let group: QuotaGroup; let bucket: Bucket; let length: TimeInterval }
        var short: [Limit] = [], long: [Limit] = []
        for source in setUp {
            guard let report = source.report, let group = report.mainGroup else { continue }
            let title = report.groups.count > 1 ? group.shortName : source.name
            let timed = group.buckets.compactMap { b in b.window.length.map { (bucket: b.current(at: now), length: $0) } }
                .sorted { $0.length < $1.length }
            guard let first = timed.first else { continue }
            let limit = Limit(title: title, source: source.name, group: group, bucket: first.bucket, length: first.length)
            if first.length < shortWindow { short.append(limit) } else { long.append(limit) }
        }
        let pool: [Limit]
        if !short.isEmpty {
            pool = short
        } else if let shortest = long.map(\.length).min() {
            pool = long.filter { $0.length == shortest }
        } else {
            let noUsage = setUp.contains { $0.error != nil } ? "?%" : "…"
            let tip = noUsage == "…" ? "Reading usage…" : "No usage yet." + notes
            return MenuBarReading(text: noUsage, tooltip: tip)
        }

        func describe(_ l: Limit, _ detail: String) -> MenuBarReading {
            let pct = Format.percent(l.bucket.remaining)
            return MenuBarReading(text: pct, tooltip: "\(l.title) · \(l.bucket.window.label): \(detail)" + notes,
                                  limit: .init(sourceName: l.source, group: l.group, window: l.bucket.window))
        }

        // 1. Used up.
        if let out = pool.first(where: { $0.bucket.remaining <= 0 }) {
            let until = out.bucket.resetsAt.map { " until it resets at \(time($0))" } ?? ""
            return describe(out, "used up\(until).")
        }

        // 2. On course to run out before it resets.
        var soonest: (limit: Limit, emptyIn: TimeInterval)?
        for l in pool {
            guard let resetsAt = l.bucket.resetsAt else { continue }
            let resetIn = resetsAt.timeIntervalSince(now)
            let elapsed = l.length - resetIn
            let used = l.bucket.used
            guard used > 0 else { continue }
            let emptyIn = elapsed <= 0 ? 0 : l.bucket.remaining / (used / elapsed)
            guard emptyIn < resetIn else { continue }
            if soonest == nil || emptyIn < soonest!.emptyIn { soonest = (l, emptyIn) }
        }
        if let (l, emptyIn) = soonest {
            let resets = time(l.bucket.resetsAt!)
            return describe(l, "\(Format.percent(l.bucket.remaining)) left. On course to run out at \(time(now.addingTimeInterval(emptyIn))), before it resets at \(resets).")
        }

        // 3. Resets soonest.
        var first: Limit?
        for l in pool {
            guard let resetsAt = l.bucket.resetsAt else { continue }
            if first == nil || resetsAt < first!.bucket.resetsAt! { first = l }
        }
        if let l = first {
            let resetIn = Format.duration(l.bucket.resetsAt!.timeIntervalSince(now))
            return describe(l, "\(Format.percent(l.bucket.remaining)) left. Nothing is on course to run out; this one resets soonest, in \(resetIn).")
        }

        // 4. No window has started.
        let l = pool[0]
        return describe(l, "\(Format.percent(l.bucket.remaining)) left. No window has started.")
    }

    /// "3:00 PM" or "15:00", as the Mac's region settings say.
    @Sendable public static func clockTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }
}
