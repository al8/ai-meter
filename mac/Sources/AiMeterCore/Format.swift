import Foundation

public enum Format {
    /// Compact time until a reset: "<1m", "42m", "4h 10m", "3d 8h".
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(seconds, 0) / 60).rounded(.down))
        if minutes < 1 { return "<1m" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 {
            let m = minutes % 60
            return m == 0 ? "\(hours)h" : "\(hours)h \(m)m"
        }
        let days = hours / 24, h = hours % 24
        return h == 0 ? "\(days)d" : "\(days)d \(h)h"
    }

    /// The clock time a limit resets at, when that's within 12 hours, on
    /// the Mac's own 12- or 24-hour clock ("5:15 PM", "17:15"). nil for a
    /// reset further off, or already passed.
    public static func resetClock(_ resetsAt: Date, now: Date, locale: Locale = .current,
                                  timeZone: TimeZone = .current) -> String? {
        let left = resetsAt.timeIntervalSince(now)
        guard left > 0, left < 12 * 3600 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: resetsAt)
    }

    /// Compact age since a reading: "just now", "16s ago", "2m ago", "1h 12m ago".
    public static func age(_ seconds: TimeInterval) -> String {
        let secs = Int(max(seconds, 0).rounded(.down))
        if secs < 5 { return "just now" }
        if secs < 60 { return "\(secs)s ago" }
        return "\(duration(seconds)) ago"
    }

    /// Whole percent, rounded down so a nearly empty bucket never reads
    /// as more than it holds (0.995 → "99%", not "100%").
    public static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100 + 1e-9).rounded(.down)))%"
    }
}
