import Foundation
import Testing
@testable import AiMeterCore

/// `limits.json`, for other programs to read (docs/limits-file.md).
@Suite struct LimitsFileTests {
    /// 2026-12-25 02:40 UTC.
    private let now = Date(timeIntervalSince1970: 1_798_166_400)
    private let failed = UsageError(summary: "timed out", hint: "Try it in a terminal.")
    private let missing = UsageError(summary: "not found", hint: "Install it.", offersRetry: true)

    private func at(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

    private func bucket(_ window: QuotaWindow, _ left: Double, _ resetsAt: Date?) -> Bucket {
        Bucket(id: "\(window)", name: window.label, window: window, remaining: left, resetsAt: resetsAt)
    }

    private func report(_ buckets: [Bucket], fetchedAt: Date? = nil) -> UsageReport {
        UsageReport(groups: [QuotaGroup(name: "Plan", models: [], buckets: buckets)], fetchedAt: fetchedAt ?? now)
    }

    private func source(_ report: UsageReport?, _ error: UsageError? = nil, isOff: Bool = false) -> LimitsFile.Source {
        .init(id: "codex", name: "Codex", report: report, error: error, isOff: isOff)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func file(_ sources: [LimitsFile.Source], pressure: MenuBarPressure = .normal,
                      at date: Date? = nil) throws -> [String: Any] {
        try object(LimitsFile.contents(sources: sources, pressure: pressure, at: date ?? now))
    }

    private func onlySource(_ source: LimitsFile.Source) throws -> [String: Any] {
        try #require((try file([source])["sources"] as? [[String: Any]])?.first)
    }

    /// The one limit in a file with one source, one group and one limit.
    private func onlyLimit(_ bucket: Bucket, at date: Date? = nil) throws -> [String: Any] {
        let sources = try file([source(report([bucket]))], at: date)["sources"] as? [[String: Any]]
        let groups = sources?.first?["groups"] as? [[String: Any]]
        return try #require((groups?.first?["limits"] as? [[String: Any]])?.first)
    }

    private func isNull(_ value: Any?) -> Bool { value is NSNull }

    // MARK: The documentation

    @Test func matchesTheExampleInTheDocs() throws {
        let docs = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../docs/limits-file.md").standardizedFileURL
        let text = try String(contentsOf: docs, encoding: .utf8)
        let start = try #require(text.range(of: "```json\n"))
        let end = try #require(text.range(of: "\n```", range: start.upperBound..<text.endIndex))
        let example = try object(Data(text[start.upperBound..<end.lowerBound].utf8))

        let weekly = at(1_798_425_600)
        // Weekly first, as `agy` lists them.
        let antigravity = UsageReport(groups: [
            QuotaGroup(name: "Gemini Models", models: ["Gemini 4 Neon", "Gemini 4 Carbon"], buckets: [
                bucket(.weekly, 0.29, weekly), bucket(.fiveHour, 0.575, at(1_798_173_600)),
            ]),
            QuotaGroup(name: "Claude and GPT models", models: ["Claude Opus 5.5", "Claude Sonnet 5.5"], buckets: [
                bucket(.weekly, 1, nil), bucket(.fiveHour, 1, nil),
            ]),
        ], fetchedAt: now)
        let claude = report([bucket(.fiveHour, 0, at(1_798_170_000)), bucket(.weekly, 0.64, weekly)])
        let codex = report([bucket(.minutes(43200), 0.89, at(1_799_894_400))], fetchedAt: at(1_798_165_200))
        let made = try file([
            .init(id: "antigravity", name: "Antigravity", report: antigravity, error: nil),
            .init(id: "claude", name: "Claude Code", report: claude, error: nil),
            .init(id: "codex", name: "Codex", report: codex, error: UsageError(
                summary: CodexError.timedOut.summary, hint: CodexProvider.hint(for: .timedOut))),
        ], pressure: MenuBarPressure(thermal: 1, memory: 0))
        #expect(made as NSDictionary == example as NSDictionary)
    }

    // MARK: Status

    @Test func okHasNoError() throws {
        let s = try onlySource(source(report([bucket(.weekly, 0.5, nil)])))
        #expect(s["status"] as? String == "ok")
        #expect(isNull(s["error"]))
        #expect((s["groups"] as? [Any])?.count == 1)
    }

    @Test func offHidesTheLastReading() throws {
        let s = try onlySource(source(report([bucket(.weekly, 0.5, nil)]), failed, isOff: true))
        #expect(s["status"] as? String == "off")
        #expect(isNull(s["error"]))
        #expect((s["groups"] as? [Any])?.isEmpty == true)
    }

    @Test func loadingBeforeTheFirstRead() throws {
        let s = try onlySource(source(nil))
        #expect(s["status"] as? String == "loading")
        #expect(isNull(s["error"]))
        #expect((s["groups"] as? [Any])?.isEmpty == true)
    }

    @Test func missingToolIsNotSetUp() throws {
        let s = try onlySource(source(nil, missing))
        let error = try #require(s["error"] as? [String: Any])
        #expect(s["status"] as? String == "not_set_up")
        #expect(error["message"] as? String == "not found")
        #expect(error["hint"] as? String == "Install it.")
        #expect(isNull(error["last_good_at"]))
        #expect((s["groups"] as? [Any])?.isEmpty == true)
    }

    @Test func aToolThatGoesMissingLaterIsAnErrorWithItsLastLimits() throws {
        let s = try onlySource(source(report([bucket(.weekly, 0.5, nil)], fetchedAt: at(1_798_165_200.9)), missing))
        let error = try #require(s["error"] as? [String: Any])
        #expect(s["status"] as? String == "error")
        #expect(error["last_good_at"] as? Int == 1_798_165_200)
        #expect((s["groups"] as? [Any])?.count == 1)
    }

    @Test func anErrorWithNoReadingHasNullsAndNoGroups() throws {
        let s = try onlySource(source(nil, UsageError(summary: "HTTP 500")))
        let error = try #require(s["error"] as? [String: Any])
        #expect(s["status"] as? String == "error")
        #expect(isNull(error["hint"]))
        #expect(isNull(error["last_good_at"]))
        #expect((s["groups"] as? [Any])?.isEmpty == true)
    }

    // MARK: Limits

    @Test func aPassedResetReadsFullEvenWhileFailing() throws {
        let used = report([bucket(.fiveHour, 0.1, now.addingTimeInterval(60))])
        let later = try file([source(used, failed)], at: now.addingTimeInterval(61))
        let s = try #require((later["sources"] as? [[String: Any]])?.first)
        let limit = try #require(((s["groups"] as? [[String: Any]])?.first?["limits"] as? [[String: Any]])?.first)
        #expect(s["status"] as? String == "error")
        #expect(limit["remaining_percent"] as? Double == 100)
        #expect(isNull(limit["resets_at"]))
        #expect(limit["pace"] as? String == "not_started")
        #expect((later["menu_bar"] as? [String: Any])?["text"] as? String == "100%")
    }

    @Test func paceWords() throws {
        let inOneHour = now.addingTimeInterval(3600)  // 80% of the 5 hours has passed
        #expect(try onlyLimit(bucket(.fiveHour, 1, nil))["pace"] as? String == "not_started")
        #expect(try onlyLimit(bucket(.fiveHour, 0.5, inOneHour))["pace"] as? String == "on_pace")
        #expect(try onlyLimit(bucket(.fiveHour, 0.1, inOneHour))["pace"] as? String == "ahead")
        #expect(try onlyLimit(bucket(.fiveHour, 0, inOneHour))["pace"] as? String == "exhausted")
        #expect(try onlyLimit(bucket(.fiveHour, 0.5, nil))["pace"] as? String == "unknown")
    }

    @Test func windows() throws {
        for (window, label, minutes) in [
            (QuotaWindow.minutes(43200), "30-day", 43200), (.minutes(720), "12-hour", 720),
            (.minutes(90), "90-minute", 90), (.other("daily"), "daily", nil), (.other(""), "Limit", nil),
        ] as [(QuotaWindow, String, Int?)] {
            let limit = try onlyLimit(bucket(window, 0.5, nil))
            #expect(limit["label"] as? String == label)
            #expect(limit["window_minutes"] as? Int == minutes)
            #expect(isNull(limit["window_minutes"]) == (minutes == nil))
        }
    }

    @Test func percentIsRoundedDownToOneDecimal() throws {
        for (left, text) in [(0.573, "57.3"), (0.5759, "57.5"), (1 - 0.71, "29"), (0.9999, "99.9"),
                             (0.0004, "0"), (1.0, "100")] {
            let data = LimitsFile.contents(sources: [source(report([bucket(.fiveHour, left, nil)]))],
                                           pressure: .normal, at: now)
            #expect(String(decoding: data, as: UTF8.self).contains("\"remaining_percent\" : \(text),"))
        }
    }

    @Test func resetTimesAreRoundedToTheMinute() throws {
        // A source's reset time can wobble around the minute between reads.
        for wobble in [-0.4, 0, 0.4] {
            let limit = try onlyLimit(bucket(.fiveHour, 0.5, at(1_798_173_600 + wobble)))
            #expect(limit["resets_at"] as? Int == 1_798_173_600)
        }
    }

    // MARK: The menu bar and the Mac

    @Test func menuBarPointsAtItsLimit() throws {
        let gemini = UsageReport(groups: [
            QuotaGroup(name: "Claude and GPT models", models: [], buckets: [bucket(.fiveHour, 0.2, nil)]),
            QuotaGroup(name: "Gemini Models", models: [], buckets: [bucket(.fiveHour, 0.419, nil)]),
        ], fetchedAt: now)
        let menuBar = try #require(try file([
            .init(id: "antigravity", name: "Antigravity", report: gemini, error: nil),
        ])["menu_bar"] as? [String: Any])
        #expect(menuBar["text"] as? String == "41%")
        #expect(menuBar["source"] as? String == "antigravity")
        #expect(menuBar["group"] as? String == "Gemini")
        #expect(menuBar["window_minutes"] as? Int == 300)
    }

    @Test func menuBarWithoutANumberPointsNowhere() throws {
        let reading = report([bucket(.fiveHour, 0.5, nil)])
        for (source, text) in [(source(nil), "…"), (source(nil, failed), "?%"), (source(nil, missing), "–"),
                               (source(reading, isOff: true), "–")] {
            let menuBar = try #require(try file([source])["menu_bar"] as? [String: Any])
            #expect(menuBar["text"] as? String == text)
            #expect(isNull(menuBar["source"]) && isNull(menuBar["group"]) && isNull(menuBar["window_minutes"]))
        }
    }

    @Test func pressureWords() throws {
        func mac(_ thermal: Int, _ memory: Int) throws -> [String]? {
            let mac = try file([], pressure: MenuBarPressure(thermal: thermal, memory: memory))["mac"] as? [String: String]
            return mac.map { [$0["thermal_pressure"] ?? "", $0["memory_pressure"] ?? ""] }
        }
        #expect(try mac(0, 0) == ["nominal", "normal"])
        #expect(try mac(1, 1) == ["moderate", "warning"])
        #expect(try mac(2, 2) == ["heavy", "critical"])
        #expect(try mac(3, 2) == ["trapping", "critical"])
        #expect(try mac(4, 2) == ["sleeping", "critical"])
    }

    @Test func sameInputGivesTheSameBytes() {
        let sources = [source(report([bucket(.fiveHour, 0.5, now.addingTimeInterval(3600))]), failed)]
        let first = LimitsFile.contents(sources: sources, pressure: .normal, at: now)
        #expect(LimitsFile.contents(sources: sources, pressure: .normal, at: now.addingTimeInterval(30)) == first)
    }
}

@Suite struct LimitsFileWriterTests {
    private let early = Date(timeIntervalSince1970: 1_798_166_400)
    private let late = Date(timeIntervalSince1970: 1_798_166_430)

    /// Runs `body` with a file URL in a folder that doesn't exist yet.
    private func withFile(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "limits-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "limits.json"))
    }

    private func attributes(_ url: URL) throws -> (modified: Date?, inode: Int?) {
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        return (a[.modificationDate] as? Date, a[.systemFileNumber] as? Int)
    }

    @Test func makesTheFolderAndLeavesNoTemporaryFile() throws {
        try withFile { url in
            var writer = LimitsFileWriter(url: url)
            try writer.update(Data("a".utf8))
            try writer.update(Data("b".utf8))
            #expect(try Data(contentsOf: url) == Data("b".utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["limits.json"])
        }
    }

    @Test func unchangedContentsOnlyMoveTheModifiedTime() throws {
        try withFile { url in
            var writer = LimitsFileWriter(url: url)
            try writer.update(Data("a".utf8), at: early)
            let before = try attributes(url)
            try writer.update(Data("a".utf8), at: late)
            let after = try attributes(url)
            #expect(after.modified == late)
            #expect(after.inode == before.inode)
        }
    }

    /// The old file stays whole for whoever has it open.
    @Test func newContentsReplaceTheFile() throws {
        try withFile { url in
            var writer = LimitsFileWriter(url: url)
            try writer.update(Data("old".utf8))
            let open = try FileHandle(forReadingFrom: url)
            try writer.update(Data("new".utf8))
            #expect(try open.readToEnd() == Data("old".utf8))
            #expect(try Data(contentsOf: url) == Data("new".utf8))
        }
    }

    @Test func writesAgainAfterTheFileIsDeleted() throws {
        try withFile { url in
            var writer = LimitsFileWriter(url: url)
            try writer.update(Data("a".utf8))
            try FileManager.default.removeItem(at: url)
            try writer.update(Data("a".utf8))
            #expect(try Data(contentsOf: url) == Data("a".utf8))
        }
    }

    @Test func aFailedWriteThrowsAndTheNextOneTriesAgain() throws {
        try withFile { url in
            // A file where the folder should be.
            let folder = url.deletingLastPathComponent()
            try Data().write(to: folder)
            var writer = LimitsFileWriter(url: url)
            #expect(throws: (any Error).self) { try writer.update(Data("a".utf8)) }
            try FileManager.default.removeItem(at: folder)
            try writer.update(Data("a".utf8))
            #expect(try Data(contentsOf: url) == Data("a".utf8))
        }
    }
}
