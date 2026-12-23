import Foundation

public enum AgyError: Error, Sendable, Equatable {
    /// No `agy` binary in any of the places looked.
    case notInstalled
    /// `agy` ran longer than the timeout and was stopped.
    case timedOut
    /// `agy` exited non-zero; carries the end of its stderr.
    case failed(status: Int32, message: String)
    /// The CLI answered but not with a successful usage report (signed out,
    /// say); carries its status and response text.
    case unsuccessful(status: String, message: String)
    /// Output that isn't the expected JSON.
    case unreadable(String)

    public var summary: String {
        switch self {
        case .notInstalled: "Antigravity CLI (agy) not found"
        case .timedOut: "agy usage timed out"
        case .failed(let status, let message):
            message.isEmpty ? "agy exited with status \(status)" : message
        case .unsuccessful(let status, let message):
            message.isEmpty ? "agy reported \(status)" : message
        case .unreadable(let detail): "Couldn't read agy output: \(detail)"
        }
    }
}

/// Parses `agy usage --json`. Its answer looks like:
///
/// ```text
/// {"status":"SUCCESS", "response":"<tab-separated table>",
///  "command":{"name":"usage","data":{"groups":[
///    {"name":"Gemini Models",
///     "description":"Models within this group: Gemini 4 Neon, …",
///     "buckets":[{"id":"gemini-5h","window":"5h",
///                 "remaining_fraction":0.95,"reset_time":"2026-12-09T23:42:34Z"}, …]}]}}}
/// ```
///
/// A bucket whose window hasn't started has an empty `reset_time` (agy
/// 1.6.3) or none. agy 1.5 sent `1970-01-01T00:00:00Z`, which reads as a
/// reset already passed: full and not started all the same.
public enum UsageParser {
    public static func parse(_ data: Data, fetchedAt: Date = Date()) throws(AgyError) -> UsageReport {
        let envelope = try decodeEnvelope(data)

        let status = envelope.status ?? ""
        guard status.uppercased() == "SUCCESS" else {
            let text = (envelope.response ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            throw .unsuccessful(status: status.isEmpty ? "no status" : status, message: text)
        }
        guard let rawGroups = envelope.command?.data?.groups else {
            throw .unreadable("no quota groups in the answer")
        }

        let groups = rawGroups.map { raw in
            QuotaGroup(
                name: raw.name,
                models: models(from: raw.description),
                buckets: (raw.buckets ?? []).compactMap(bucket)
            )
        }
        return UsageReport(groups: groups, fetchedAt: fetchedAt)
    }

    /// The CLI may print other lines (an update notice, say) around its JSON,
    /// so when the whole output doesn't decode, try each line that looks
    /// like an object, last first.
    private static func decodeEnvelope(_ data: Data) throws(AgyError) -> Envelope {
        let decoder = JSONDecoder()
        if let env = try? decoder.decode(Envelope.self, from: data) { return env }
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(whereSeparator: \.isNewline).reversed()
        where line.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
            if let env = try? decoder.decode(Envelope.self, from: Data(line.utf8)) { return env }
        }
        let preview = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)
        throw .unreadable(preview.isEmpty ? "empty output" : String(preview))
    }

    private static func bucket(_ raw: RawBucket) -> Bucket? {
        guard let fraction = raw.remaining_fraction else { return nil }
        let window = QuotaWindow(raw: raw.window)
        return Bucket(
            id: raw.id ?? raw.name ?? window.label,
            name: raw.name ?? window.label,
            window: window,
            remaining: fraction,
            resetsAt: raw.reset_time.flatMap(parseDate)
        )
    }

    static func models(from description: String?) -> [String] {
        guard let description else { return [] }
        let marker = "Models within this group:"
        guard let range = description.range(of: marker) else { return [] }
        return description[range.upperBound...]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))) }
            .filter { !$0.isEmpty }
    }

    static func parseDate(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        let plain = ISO8601DateFormatter()
        if let d = plain.date(from: s) { return d }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: s)
    }

    // MARK: Wire format

    private struct Envelope: Decodable {
        let status: String?
        let response: String?
        let command: Command?
    }

    private struct Command: Decodable {
        let name: String?
        let data: Payload?
    }

    private struct Payload: Decodable {
        let groups: [RawGroup]?
    }

    private struct RawGroup: Decodable {
        let name: String
        let description: String?
        let buckets: [RawBucket]?
    }

    private struct RawBucket: Decodable {
        let id: String?
        let name: String?
        let window: String?
        let remaining_fraction: Double?
        let reset_time: String?
    }
}
