import Foundation
import Testing
@testable import AiMeterCore

@Suite struct CodexTests {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    /// A Free plan's answer, as `codex app-server` gave it (ids trimmed).
    private let freeAnswer = """
    {"id":1,"result":{"ordinaryUsageAllowed":true,"rateLimits":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":11,"windowDurationMins":43200,"resetsAt":1799908994},"secondary":null,"credits":{"hasCredits":false,"unlimited":false,"balance":null},"individualLimit":null,"spendControlReached":false,"planType":"free","rateLimitReachedType":null},"rateLimitsByLimitId":{"codex":{"limitId":"codex","limitName":null,"normalModelSlug":null,"primary":{"usedPercent":11,"windowDurationMins":43200,"resetsAt":1799908994},"secondary":null,"credits":{"hasCredits":false,"unlimited":false,"balance":null},"individualLimit":null,"spendControlReached":false,"planType":"free","rateLimitReachedType":null}},"rateLimitResetCredits":{"availableCount":0,"credits":[]},"accountId":"x","rateLimitUpsell":null}}
    """

    @Test func readsFreePlanThirtyDayWindow() throws {
        let report = try CodexUsageParser.parse(data(freeAnswer))
        #expect(report.groups.count == 1)
        let plan = report.groups[0]
        #expect(plan.buckets.count == 1)
        let bucket = plan.buckets[0]
        #expect(bucket.window == .minutes(43200))
        #expect(bucket.window.label == "30-day")
        #expect(bucket.window.length == TimeInterval(30 * 86400))
        #expect(abs(bucket.remaining - 0.89) < 1e-9)
        #expect(bucket.resetsAt == Date(timeIntervalSince1970: 1799908994))
        #expect(plan.fiveHour == nil)
    }

    @Test func readsPaidPlanWindowsShortestFirst() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1800000000},"secondary":{"usedPercent":42,"windowDurationMins":300,"resetsAt":1799990000}}}}"#
        let plan = try CodexUsageParser.parse(data(answer)).groups[0]
        #expect(plan.buckets.map(\.window) == [.fiveHour, .weekly])
        #expect(abs((plan.fiveHour?.remaining ?? 0) - 0.58) < 1e-9)
        #expect(abs((plan.weekly?.remaining ?? 0) - 0.95) < 1e-9)
    }

    /// The first is the blue bar; test_shortest_window_matches_the_mac is the
    /// firmware's side.
    @Test func shortestWindowComesFirst() {
        func first(_ windows: QuotaWindow...) -> QuotaWindow? {
            QuotaGroup(name: "Plan", models: [], buckets: windows.map {
                Bucket(id: $0.label, name: $0.label, window: $0, remaining: 1, resetsAt: nil)
            }).shortestFirst.first?.window
        }
        #expect(first(.weekly, .fiveHour) == .fiveHour)
        #expect(first(.minutes(43200)) == .minutes(43200))
        #expect(first(.weekly) == .weekly)
        #expect(first(.weekly, .minutes(1440)) == .minutes(1440))
        #expect(first(.other(""), .weekly) == .weekly)
    }

    // MARK: Free tier: one 30-day window

    @Test func freePlanPaceUsesThirtyDays() throws {
        let bucket = try CodexUsageParser.parse(data(freeAnswer)).groups[0].buckets[0]
        let reset = Date(timeIntervalSince1970: 1799908994)
        // A day into 30, 11% used: ahead of the 3.3% the time allows.
        let now = reset.addingTimeInterval(-29 * 86400)
        #expect(abs((bucket.elapsedFraction(at: now) ?? -1) - 1.0 / 30) < 1e-9)
        #expect(bucket.pace(at: now) == .ahead)
        // 20 days in, 11% used is well within pace.
        #expect(bucket.pace(at: reset.addingTimeInterval(-10 * 86400)) == .onPace)
        // Once the reset passes, it reads full until the next poll.
        #expect(bucket.current(at: reset.addingTimeInterval(1)).remaining == 1)
    }

    // MARK: Paid tier: 5-hour and weekly windows

    /// The paid shape as Codex sends it: 5-hour as primary, weekly as secondary.
    private let paidAnswer = #"{"id":1,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":42,"windowDurationMins":300,"resetsAt":1800009000},"secondary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1800302400},"planType":"plus"}}}"#

    @Test func readsPaidPlanFiveHourAndWeekly() throws {
        let plan = try CodexUsageParser.parse(data(paidAnswer)).groups[0]
        #expect(plan.name == CodexUsageParser.groupName)
        #expect(plan.buckets.map(\.window) == [.fiveHour, .weekly])
        #expect(plan.buckets.map(\.name) == ["5-hour", "Weekly"])
        #expect(Set(plan.buckets.map(\.id)).count == 2)
        let fiveHour = try #require(plan.fiveHour), weekly = try #require(plan.weekly)
        #expect(abs(fiveHour.remaining - 0.58) < 1e-9)
        #expect(abs(weekly.remaining - 0.95) < 1e-9)
        // Halfway through both windows: 42% and 5% used are both on pace.
        let now = Date(timeIntervalSince1970: 1800009000 - 9000)
        #expect(fiveHour.pace(at: now) == .onPace)
        #expect(weekly.pace(at: Date(timeIntervalSince1970: 1800302400 - 302400)) == .onPace)
    }

    @Test func paidPlanWindowThatHasntStarted() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":0,"windowDurationMins":300,"resetsAt":null},"secondary":{"usedPercent":3,"windowDurationMins":10080,"resetsAt":null}}}}"#
        let plan = try CodexUsageParser.parse(data(answer)).groups[0]
        #expect(plan.fiveHour?.resetsAt == nil)
        #expect(plan.fiveHour?.pace(at: Date()) == .notStarted)
        // Used but with no reset time: the pace can't be worked out.
        #expect(plan.weekly?.pace(at: Date()) == .unknown)
    }

    @Test func paidPlanAtItsLimitIsExhausted() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":1800009000},"secondary":{"usedPercent":61,"windowDurationMins":10080,"resetsAt":1800302400}}}}"#
        let plan = try CodexUsageParser.parse(data(answer)).groups[0]
        #expect(plan.fiveHour?.pace(at: Date(timeIntervalSince1970: 1800000000)) == .exhausted)
    }

    @Test func bucketIdsStayUniqueWhateverTheWindows() throws {
        // Two windows with the same length, or none, must still be told apart.
        for windows in [#""windowDurationMins":300"#, #""windowDurationMins":null"#] {
            let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":1,"# + windows + #"},"secondary":{"usedPercent":2,"# + windows + #"}}}}"#
            let ids = try CodexUsageParser.parse(data(answer)).groups[0].buckets.map(\.id)
            #expect(ids.count == 2 && Set(ids).count == 2, "ids \(ids) for \(windows)")
        }
    }

    @Test func aWindowWithoutUsageIsSkipped() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":42,"windowDurationMins":300},"secondary":{"windowDurationMins":10080}}}}"#
        let plan = try CodexUsageParser.parse(data(answer)).groups[0]
        #expect(plan.buckets.map(\.window) == [.fiveHour])
    }

    @Test func prefersTheCodexLimitOverTheLegacyView() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":90,"windowDurationMins":300}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":10,"windowDurationMins":300}},"codex_spark":{"primary":{"usedPercent":70,"windowDurationMins":300}}}}}"#
        let plan = try CodexUsageParser.parse(data(answer)).groups[0]
        #expect(abs((plan.fiveHour?.remaining ?? 0) - 0.9) < 1e-9)
    }

    @Test func overHundredPercentReadsEmpty() throws {
        let answer = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":130,"windowDurationMins":300,"resetsAt":1799990000}}}}"#
        #expect(try CodexUsageParser.parse(data(answer)).groups[0].fiveHour?.remaining == 0)
    }

    @Test func errorReplyIsRefused() {
        let answer = #"{"id":1,"error":{"code":-32600,"message":"Not signed in"}}"#
        #expect(throws: CodexError.refused("Not signed in")) { try CodexUsageParser.parse(data(answer)) }
        #expect(throws: CodexError.self) { try CodexUsageParser.parse(data("not json")) }
        #expect(throws: CodexError.self) { try CodexUsageParser.parse(data(#"{"id":1,"result":{}}"#)) }
    }

    @Test func spotsTheReply() {
        #expect(CodexUsageParser.isReply(data(#"{"id":1,"result":{}}"#), to: 1))
        #expect(CodexUsageParser.isReply(data(#"{"id":1,"error":{"message":"x"}}"#), to: 1))
        #expect(!CodexUsageParser.isReply(data(#"{"id":0,"result":{}}"#), to: 1))
        #expect(!CodexUsageParser.isReply(data(#"{"method":"remoteControl/status/changed","params":{}}"#), to: 1))
        #expect(!CodexUsageParser.isReply(data("garbage"), to: 1))
    }

    @Test func windowLabels() {
        #expect(QuotaWindow(minutes: 300) == .fiveHour)
        #expect(QuotaWindow(minutes: 10080) == .weekly)
        #expect(QuotaWindow(minutes: 1440).label == "1-day")
        #expect(QuotaWindow(minutes: 120).label == "2-hour")
        #expect(QuotaWindow(minutes: 90).label == "90-minute")
    }

    @Test func locatesCodex() {
        let home = URL(fileURLWithPath: "/Users/me")
        let found: Set<String> = ["/opt/homebrew/bin/codex", "/custom/codex", "/Users/me/.npm-global/bin/codex"]
        let isExec = { (p: String) in found.contains(p) }
        #expect(CodexCLI.locate(environment: ["CODEX_PATH": "/custom/codex"], home: home, isExecutable: isExec)?.path == "/custom/codex")
        #expect(CodexCLI.locate(environment: [:], home: home, isExecutable: isExec)?.path == "/opt/homebrew/bin/codex")
        #expect(CodexCLI.locate(environment: [:], home: home, isExecutable: { $0 == "/Users/me/.npm-global/bin/codex" })?.path == "/Users/me/.npm-global/bin/codex")
        #expect(CodexCLI.locate(environment: ["PATH": "/a:/b"], home: home, isExecutable: { $0 == "/b/codex" })?.path == "/b/codex")
        #expect(CodexCLI.locate(environment: [:], home: home, isExecutable: { _ in false }) == nil)
    }
}
