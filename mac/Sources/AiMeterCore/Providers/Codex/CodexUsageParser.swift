import Foundation

/// Reads `codex app-server`'s answer to `account/rateLimits/read`. No I/O.
///
/// ```text
/// {"id":1,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":11,
///   "windowDurationMins":43200,"resetsAt":1799908994},"secondary":null,
///   "planType":"free",…},"rateLimitsByLimitId":{"codex":{…}},…}}
/// ```
///
/// `usedPercent` is the share used, 0–100 (it can go past 100).
/// `resetsAt` is in seconds since 1970. Which windows there are depends on
/// the plan: Free has one 30-day window; paid plans have 5-hour and weekly.
/// Limits for other models (`rateLimitsByLimitId` entries other than
/// `codex`) aren't shown.
public enum CodexUsageParser {
    /// The name of the one group a Codex reading has.
    public static let groupName = "Plan"

    /// Whether a line of app-server output is the reply to request `id`.
    static func isReply(_ line: Data, to id: Int) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let replyID = object["id"] as? Int
        else { return false }
        return replyID == id && (object["result"] != nil || object["error"] != nil)
    }

    public static func parse(_ line: Data, fetchedAt: Date = Date()) throws(CodexError) -> UsageReport {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else {
            let preview = String(decoding: line, as: UTF8.self).prefix(120)
            throw .unreadable(preview.isEmpty ? "empty output" : String(preview))
        }
        if let error = reply.error { throw .refused(error.message ?? "") }
        guard let result = reply.result,
              let snapshot = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits
        else { throw .unreadable("no rate limits in the answer") }

        let buckets = [("primary", snapshot.primary), ("secondary", snapshot.secondary)]
            .compactMap { slot, raw in raw.flatMap { bucket($0, slot: slot) } }
            .sorted { ($0.window.length ?? .infinity) < ($1.window.length ?? .infinity) }
        guard !buckets.isEmpty else { throw .unreadable("no limits in the answer") }
        return UsageReport(
            groups: [QuotaGroup(name: groupName, models: [], buckets: buckets)],
            fetchedAt: fetchedAt
        )
    }

    /// `slot` keeps the two ids apart even when both windows have the same
    /// length, or none: the panel lists buckets by id.
    private static func bucket(_ raw: Window, slot: String) -> Bucket? {
        guard let usedPercent = raw.usedPercent else { return nil }
        let window = raw.windowDurationMins.map(QuotaWindow.init(minutes:)) ?? .other("")
        return Bucket(
            id: "codex-\(slot)",
            name: window.label,
            window: window,
            remaining: 1 - usedPercent / 100,
            resetsAt: raw.resetsAt.map { Date(timeIntervalSince1970: $0) }
        )
    }

    // MARK: Wire format

    private struct Reply: Decodable {
        let result: Result?
        let error: RPCError?
    }

    private struct RPCError: Decodable {
        let message: String?
    }

    private struct Result: Decodable {
        let rateLimits: Snapshot?
        let rateLimitsByLimitId: [String: Snapshot]?
    }

    private struct Snapshot: Decodable {
        let primary: Window?
        let secondary: Window?
    }

    private struct Window: Decodable {
        let usedPercent: Double?
        let windowDurationMins: Int?
        let resetsAt: Double?
    }
}
