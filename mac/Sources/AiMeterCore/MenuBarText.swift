import Foundation

extension UsageReport {
    /// The group the menu bar and the display show: Gemini, or the first if
    /// none is named so.
    public var mainGroup: QuotaGroup? {
        groups.first { $0.name.localizedCaseInsensitiveContains("gemini") } ?? groups.first
    }
}

/// The menu bar's number.
public enum MenuBarText {
    /// What's left of the first source that's set up on this Mac, in panel
    /// order (Antigravity, Claude Code, Codex): its main group's 5-hour
    /// limit, or its shortest one (Codex's Free plan has only 30 days).
    /// A source not set up (no reading, and an error that offers Retry) is
    /// passed over. "91%"; "?%" when that source's last refresh failed or
    /// there's nothing to show; "…" before its first read; "–" when no
    /// source is set up.
    public static func text(for sources: [(report: UsageReport?, error: UsageError?)], at now: Date) -> String {
        for source in sources {
            if source.report == nil, let error = source.error, error.offersRetry { continue }
            if source.error != nil { return "?%" }
            guard let report = source.report else { return "…" }
            guard let group = report.mainGroup,
                  let bucket = group.fiveHour
                      ?? group.buckets.min(by: { ($0.window.length ?? .infinity) < ($1.window.length ?? .infinity) })
            else { return "?%" }
            return Format.percent(bucket.current(at: now).remaining)
        }
        return "–"
    }
}
