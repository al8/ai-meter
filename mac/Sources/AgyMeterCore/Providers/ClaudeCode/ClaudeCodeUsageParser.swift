import Foundation

/// Reads the two things ClaudeCodeProvider gets back: Claude Code's stored
/// sign-in, and the usage endpoint's answer. No I/O.
public enum ClaudeCodeUsageParser {
    /// The name of the one group a Claude Code reading has.
    public static let groupName = "Plan"

    /// What's needed from Claude Code's stored sign-in.
    public struct Credentials: Sendable, Equatable {
        public let accessToken: String
        /// When the token stops working; nil if the sign-in doesn't say.
        public let expiresAt: Date?

        /// True if the token has run out, or will within `margin` seconds.
        public func isExpired(at now: Date, margin: TimeInterval = 60) -> Bool {
            guard let expiresAt else { return false }
            return expiresAt.timeIntervalSince(now) <= margin
        }
    }

    /// Claude Code's sign-in, as `security find-generic-password -w` prints
    /// it: JSON, sometimes hex-encoded:
    ///
    /// ```text
    /// {"claudeAiOauth":{"accessToken":"…","expiresAt":1765400000000,…}}
    /// ```
    ///
    /// `expiresAt` is in milliseconds since 1970. nil if there's no token.
    public static func credentials(from output: Data) -> Credentials? {
        var text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.hasPrefix("{"), let decoded = hexDecoded(text) { text = decoded }
        guard let data = text.data(using: .utf8),
              let file = try? JSONDecoder().decode(CredentialsFile.self, from: data)
        else { return nil }
        guard let oauth = file.claudeAiOauth ?? file.flat, let token = oauth.accessToken, !token.isEmpty
        else { return nil }
        return Credentials(
            accessToken: token,
            expiresAt: oauth.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) }
        )
    }

    /// The usage endpoint's answer:
    ///
    /// ```text
    /// {"five_hour":{"utilization":35.0,"resets_at":"2026-12-10T02:40:00Z"},
    ///  "seven_day":{"utilization":20.0,"resets_at":"…"}, …}
    /// ```
    ///
    /// `utilization` is the percentage used, 0–100. A window that isn't
    /// running is `null`, or has no `resets_at`. Other keys (model-scoped
    /// weekly limits, extra usage) aren't shown.
    public static func usage(from data: Data, fetchedAt: Date = Date()) -> UsageReport? {
        // An error answer is an object too: insist on the usage keys, even
        // if their values are null.
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object.keys.contains("five_hour") || object.keys.contains("seven_day"),
              let answer = try? JSONDecoder().decode(Answer.self, from: data)
        else { return nil }
        let buckets = [
            bucket(answer.five_hour, id: "five_hour", window: .fiveHour),
            bucket(answer.seven_day, id: "seven_day", window: .weekly),
        ]
        return UsageReport(
            groups: [QuotaGroup(name: groupName, models: [], buckets: buckets)],
            fetchedAt: fetchedAt
        )
    }

    private static func bucket(_ raw: Window?, id: String, window: QuotaWindow) -> Bucket {
        let used = (raw?.utilization ?? 0) / 100
        return Bucket(
            id: id,
            name: window.label,
            window: window,
            remaining: 1 - used,
            resetsAt: raw?.resets_at.flatMap(parseDate)
        )
    }

    /// ISO 8601, with or without fractional seconds and with any offset:
    /// "2026-12-10T02:40:00Z", "2026-12-10T02:40:00.123456+00:00".
    static func parseDate(_ s: String) -> Date? {
        if let d = UsageParser.parseDate(s) { return d }
        // ISO8601DateFormatter takes at most milliseconds; drop the rest.
        guard let dot = s.firstIndex(of: ".") else { return nil }
        let afterDot = s[s.index(after: dot)...]
        let digits = afterDot.prefix { $0.isNumber }
        let zone = afterDot.dropFirst(digits.count)
        return UsageParser.parseDate(String(s[..<dot]) + "." + digits.prefix(3) + zone)
    }

    private static func hexDecoded(_ text: String) -> String? {
        guard text.count.isMultiple(of: 2), text.allSatisfy(\.isHexDigit) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(text.count / 2)
        var i = text.startIndex
        while i < text.endIndex {
            let j = text.index(i, offsetBy: 2)
            guard let b = UInt8(text[i..<j], radix: 16) else { return nil }
            bytes.append(b)
            i = j
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    // MARK: Wire format

    private struct CredentialsFile: Decodable {
        let claudeAiOauth: OAuth?
        /// Some versions store the fields at the top level.
        let flat: OAuth?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            claudeAiOauth = try? c.decodeIfPresent(OAuth.self, forKey: .claudeAiOauth)
            flat = try? OAuth(from: decoder)
        }

        enum CodingKeys: String, CodingKey { case claudeAiOauth }
    }

    private struct OAuth: Decodable {
        let accessToken: String?
        let expiresAt: Double?
    }

    private struct Answer: Decodable {
        let five_hour: Window?
        let seven_day: Window?
    }

    private struct Window: Decodable {
        let utilization: Double?
        let resets_at: String?
    }
}
