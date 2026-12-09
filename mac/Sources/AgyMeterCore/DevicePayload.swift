import Foundation

/// The JSON the Mac writes to the display over Bluetooth LE, version 1 of
/// docs/protocol.md:
///
/// ```text
/// {"g":[{"b":[{"r":912,"t":192,"w":300},…],"n":"Gemini"},…],"v":1}
/// {"e":"agy usage timed out","v":1}
/// ```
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
    public static func reading(_ report: UsageReport, at now: Date) -> Data {
        var groups = report.groups.prefix(maxGroups).map { group in
            WireGroup(
                n: truncated(group.shortName, toBytes: maxNameBytes),
                b: group.buckets.prefix(maxBucketsPerGroup).map { wireBucket($0.current(at: now), now: now) }
            )
        }
        while true {
            let data = encode(WireReading(v: version, g: groups))
            if data.count <= maxBytes || groups.isEmpty { return data }
            groups.removeLast()
        }
    }

    /// A failed refresh: the display shows `?%` and this message.
    public static func failure(_ message: String) -> Data {
        encode(WireFailure(v: version, e: truncated(message, toBytes: maxErrorBytes)))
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

    struct WireReading: Encodable { let v: Int; let g: [WireGroup] }
    struct WireGroup: Encodable { let n: String; let b: [WireBucket] }
    struct WireBucket: Encodable, Equatable { let w: Int; let r: Int; let t: Int }
    struct WireFailure: Encodable { let v: Int; let e: String }
}
