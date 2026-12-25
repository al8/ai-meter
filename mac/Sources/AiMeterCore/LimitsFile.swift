import Foundation

/// The JSON AiMeter keeps in `limits.json` for other programs on this Mac,
/// such as a Stream Deck plugin: version 1 of docs/limits-file.md. It holds
/// what each source has left, the limit the menu bar shows, and the Mac's
/// thermal and memory pressure. Everything is worked out as of `now`, so
/// readers need none of the app's rules.
public enum LimitsFile {
    /// Goes up only for a change that could break a program reading the file.
    public static let version = 1

    /// `~/Library/Application Support/AiMeter/limits.json`.
    public static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "AiMeter/limits.json")
    }

    /// One source's state, as the app has it.
    public struct Source: Sendable {
        public let id: String
        public let name: String
        public let report: UsageReport?
        public let error: UsageError?
        public let isOff: Bool

        public init(id: String, name: String, report: UsageReport?, error: UsageError?, isOff: Bool = false) {
            self.id = id
            self.name = name
            self.report = report
            self.error = error
            self.isOff = isOff
        }
    }

    /// The file's contents. The same input always gives the same bytes, so
    /// the writer can tell whether anything changed.
    public static func contents(sources: [Source], pressure: MenuBarPressure, at now: Date) -> Data {
        let file = File(
            version: version,
            menuBar: menuBar(sources, at: now),
            mac: Mac(thermalPressure: thermal(pressure.thermal), memoryPressure: memory(pressure.memory)),
            sources: sources.map { fileSource($0, at: now) }
        )
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // Only strings, integers and decimals, so this can't fail.
        return try! encoder.encode(file)
    }

    // MARK: Values

    private static func menuBar(_ sources: [Source], at now: Date) -> MenuBar {
        let reading = MenuBarText.reading(for: sources.filter { !$0.isOff }.map {
            MenuBarText.Source(name: $0.name, report: $0.report, error: $0.error)
        }, at: now)
        let limit = reading.limit
        return MenuBar(
            text: reading.text,
            source: Nullable(limit.flatMap { limit in sources.first { $0.name == limit.sourceName }?.id }),
            group: Nullable(limit?.group.shortName),
            windowMinutes: Nullable(limit.flatMap { minutes($0.window) })
        )
    }

    /// `SectionContent` decides, so the file and the panel agree.
    private static func fileSource(_ source: Source, at now: Date) -> FileSource {
        let status: String, report: UsageReport?, error: UsageError?
        switch SectionContent(report: source.report, error: source.error, isOff: source.isOff) {
        case .off: (status, report, error) = ("off", nil, nil)
        case .loading: (status, report, error) = ("loading", nil, nil)
        case .meters(let r, nil): (status, report, error) = ("ok", r, nil)
        case .meters(let r, let e): (status, report, error) = ("error", r, e)
        case .retry: (status, report, error) = ("not_set_up", nil, source.error)
        case .error(let e): (status, report, error) = ("error", nil, e)
        }
        return FileSource(
            id: source.id,
            name: source.name,
            status: status,
            error: Nullable(error.map {
                Failure(message: $0.summary, hint: Nullable($0.hint),
                        lastGoodAt: Nullable(report.map { Int($0.fetchedAt.timeIntervalSince1970) }))
            }),
            groups: (report?.groups ?? []).map { group in
                Group(
                    name: group.shortName,
                    models: group.models,
                    // Shortest first: `agy` may list the weekly limit first.
                    limits: group.buckets
                        .sorted { ($0.window.length ?? .infinity) < ($1.window.length ?? .infinity) }
                        .map { limit($0, at: now) }
                )
            }
        )
    }

    private static func limit(_ bucket: Bucket, at now: Date) -> Limit {
        let current = bucket.current(at: now)
        return Limit(
            label: current.window.label,
            windowMinutes: Nullable(minutes(current.window)),
            remainingPercent: percent(current.remaining),
            // To the minute: some sources' times wobble by a fraction of a
            // second between reads, which would rewrite the file every time.
            resetsAt: Nullable(current.resetsAt.map { Int(($0.timeIntervalSince1970 / 60).rounded()) * 60 }),
            pace: pace(current.pace(at: now))
        )
    }

    private static func minutes(_ window: QuotaWindow) -> Int? {
        window.length.map { Int($0 / 60) }
    }

    /// Rounded down to one decimal, like `Format.percent`, so it never reads
    /// as more than there is. A `Decimal`, so 57.3 is written as that.
    private static func percent(_ fraction: Double) -> Decimal {
        let tenths = Int((min(max(fraction, 0), 1) * 1000 + 1e-6).rounded(.down))
        return Decimal(tenths) / 10
    }

    // The file's words are written out here, not taken from the labels in
    // the panel: rewording a label mustn't break the file's readers.

    private static func pace(_ pace: Pace) -> String {
        switch pace {
        case .notStarted: "not_started"
        case .onPace: "on_pace"
        case .ahead: "ahead"
        case .exhausted: "exhausted"
        case .unknown: "unknown"
        }
    }

    private static func thermal(_ level: Int) -> String {
        switch level {
        case ...0: "nominal"
        case 1: "moderate"
        case 2: "heavy"
        case 3: "trapping"
        default: "sleeping"
        }
    }

    private static func memory(_ level: Int) -> String {
        switch level {
        case ...0: "normal"
        case 1: "warning"
        default: "critical"
        }
    }

    // MARK: File format

    /// Written as `null` when there's no value; an Optional property would be
    /// left out.
    private struct Nullable<Value: Encodable>: Encodable {
        let value: Value?
        init(_ value: Value?) { self.value = value }
        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            if let value { try container.encode(value) } else { try container.encodeNil() }
        }
    }

    private struct File: Encodable {
        let version: Int
        let menuBar: MenuBar
        let mac: Mac
        let sources: [FileSource]
    }

    private struct MenuBar: Encodable {
        let text: String
        let source: Nullable<String>
        let group: Nullable<String>
        let windowMinutes: Nullable<Int>
    }

    private struct Mac: Encodable {
        let thermalPressure: String
        let memoryPressure: String
    }

    private struct FileSource: Encodable {
        let id: String
        let name: String
        let status: String
        let error: Nullable<Failure>
        let groups: [Group]
    }

    private struct Failure: Encodable {
        let message: String
        let hint: Nullable<String>
        let lastGoodAt: Nullable<Int>
    }

    private struct Group: Encodable {
        let name: String
        let models: [String]
        let limits: [Limit]
    }

    private struct Limit: Encodable {
        let label: String
        let windowMinutes: Nullable<Int>
        let remainingPercent: Decimal
        let resetsAt: Nullable<Int>
        let pace: String
    }
}
