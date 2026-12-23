import Foundation
import Testing
@testable import AiMeterCore

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func date(_ iso: String) -> Date { UsageParser.parseDate(iso)! }

@Suite struct ParserTests {
    @Test func parsesLiveAnswer() throws {
        let report = try UsageParser.parse(fixture("usage-live"))
        #expect(report.groups.map(\.name) == ["Gemini Models", "Claude and GPT models"])

        let gemini = report.groups[0]
        #expect(gemini.shortName == "Gemini")
        #expect(gemini.models.first == "Gemini 4 Neon")
        #expect(gemini.models.count == 6)
        let fiveHour = try #require(gemini.fiveHour)
        #expect(abs(fiveHour.remaining - 0.95117) < 0.0001)
        #expect(abs((gemini.weekly?.remaining ?? 0) - 0.96835) < 0.0001)
        #expect(fiveHour.resetsAt == date("2026-12-09T23:42:34Z"))
        #expect(gemini.weekly?.resetsAt == date("2026-12-13T04:31:16Z"))

        let thirdParty = report.groups[1]
        #expect(thirdParty.shortName == "Claude/GPT")
        #expect(thirdParty.models == ["Claude Opus 5.5", "Claude Sonnet 5.5"])
        #expect(thirdParty.fiveHour?.remaining == 1)
        #expect(thirdParty.fiveHour?.resetsAt == nil)
    }

    @Test func toleratesNoiseAroundJSON() throws {
        let json = #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"G","buckets":[{"window":"5h","remaining_fraction":0.5}]}]}}}"#
        let noisy = "A new version of agy is available.\n\(json)\n"
        let report = try UsageParser.parse(Data(noisy.utf8))
        #expect(report.groups.first?.fiveHour?.remaining == 0.5)
    }

    @Test func unsuccessfulStatusIsAnError() {
        let json = #"{"status":"ERROR","response":"Please sign in to Antigravity."}"#
        #expect(throws: AgyError.unsuccessful(status: "ERROR", message: "Please sign in to Antigravity.")) {
            try UsageParser.parse(Data(json.utf8))
        }
    }

    @Test func garbageIsUnreadable() {
        #expect(throws: AgyError.unreadable("not json")) {
            try UsageParser.parse(Data("not json".utf8))
        }
        #expect(throws: AgyError.unreadable("empty output")) {
            try UsageParser.parse(Data())
        }
    }

    @Test func bucketWithoutFractionIsSkipped() throws {
        let json = #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"G","buckets":[{"window":"5h"},{"window":"weekly","remaining_fraction":0.2}]}]}}}"#
        let group = try #require(try UsageParser.parse(Data(json.utf8)).groups.first)
        #expect(group.buckets.count == 1)
        #expect(group.weekly?.remaining == 0.2)
    }

    @Test func emptyResetTimeIsNotStarted() throws {
        // agy 1.6.3's answer for a window that hasn't started.
        let json = #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"G","buckets":[{"window":"5h","remaining_fraction":1,"reset_time":""}]}]}}}"#
        let bucket = try #require(try UsageParser.parse(Data(json.utf8)).groups.first?.fiveHour)
        #expect(bucket.resetsAt == nil)
        #expect(bucket.pace(at: Date()) == .notStarted)
    }

    @Test func fractionalSecondDates() {
        #expect(UsageParser.parseDate("2026-12-09T23:42:34.123Z") != nil)
        #expect(UsageParser.parseDate("") == nil)
    }
}

@Suite struct PaceTests {
    let reset = date("2026-12-09T20:00:00Z")

    private func fiveHour(remaining: Double, resetsAt: Date?) -> Bucket {
        Bucket(id: "b", name: "b", window: .fiveHour, remaining: remaining, resetsAt: resetsAt)
    }

    @Test func notStartedWithoutReset() {
        #expect(fiveHour(remaining: 1, resetsAt: nil).pace(at: reset) == .notStarted)
        #expect(fiveHour(remaining: 0.7, resetsAt: nil).pace(at: reset) == .unknown)
    }

    @Test func aheadWhenUsingFasterThanTime() {
        // 1 hour into a 5-hour window: 20% elapsed.
        let now = reset.addingTimeInterval(-4 * 3600)
        #expect(fiveHour(remaining: 0.82, resetsAt: reset).pace(at: now) == .onPace)
        #expect(fiveHour(remaining: 0.76, resetsAt: reset).pace(at: now) == .onPace) // within margin
        #expect(fiveHour(remaining: 0.70, resetsAt: reset).pace(at: now) == .ahead)
        #expect(fiveHour(remaining: 0, resetsAt: reset).pace(at: now) == .exhausted)
    }

    @Test func passedResetReadsFull() {
        let b = fiveHour(remaining: 0.1, resetsAt: reset)
        let after = reset.addingTimeInterval(60)
        #expect(b.current(at: after).remaining == 1)
        #expect(b.current(at: after).resetsAt == nil)
        #expect(b.pace(at: after) == .notStarted)
        #expect(b.current(at: reset.addingTimeInterval(-60)).remaining == 0.1)
    }

    @Test func remainingIsClamped() {
        #expect(fiveHour(remaining: 1.3, resetsAt: nil).remaining == 1)
        #expect(fiveHour(remaining: -0.2, resetsAt: nil).remaining == 0)
    }
}

@Suite struct FormatTests {
    @Test func durations() {
        #expect(Format.duration(20) == "<1m")
        #expect(Format.duration(42 * 60) == "42m")
        #expect(Format.duration(4 * 3600 + 10 * 60 + 59) == "4h 10m")
        #expect(Format.duration(5 * 3600) == "5h")
        #expect(Format.duration(3 * 86400 + 8 * 3600 + 120) == "3d 8h")
        #expect(Format.duration(-5) == "<1m")
    }

    @Test func ages() {
        #expect(Format.age(-3) == "just now")
        #expect(Format.age(4.9) == "just now")
        #expect(Format.age(16) == "16s ago")
        #expect(Format.age(59.9) == "59s ago")
        #expect(Format.age(126) == "2m ago")
        #expect(Format.age(3600 + 12 * 60) == "1h 12m ago")
    }

    @Test func percents() {
        #expect(Format.percent(0.9536) == "95%")
        #expect(Format.percent(0.995) == "99%")
        #expect(Format.percent(1) == "100%")
        #expect(Format.percent(0.29) == "29%")
    }
}

@Suite struct LocateTests {
    @Test func prefersExplicitPathThenGeminiBin() {
        let home = URL(fileURLWithPath: "/Users/x")
        let all: Set<String> = ["/custom/agy", "/Users/x/.gemini/bin/agy", "/usr/local/bin/agy"]
        #expect(AgyCLI.locate(environment: ["AGY_PATH": "/custom/agy"], home: home, isExecutable: all.contains)?.path == "/custom/agy")
        #expect(AgyCLI.locate(environment: [:], home: home, isExecutable: all.contains)?.path == "/Users/x/.gemini/bin/agy")
        #expect(AgyCLI.locate(environment: [:], home: home, isExecutable: { _ in false }) == nil)
    }
}
