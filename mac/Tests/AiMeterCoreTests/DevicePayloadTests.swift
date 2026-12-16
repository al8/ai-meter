import Foundation
import Testing
@testable import AiMeterCore

@Suite struct DevicePayloadTests {
    let now = UsageParser.parseDate("2026-12-09T20:00:00Z")!

    private func json(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

    private func bucket(_ window: QuotaWindow, _ remaining: Double, resetIn minutes: Double?) -> Bucket {
        Bucket(id: "\(window)", name: "", window: window, remaining: remaining,
               resetsAt: minutes.map { now.addingTimeInterval($0 * 60) })
    }

    @Test func encodesTheProtocolExample() {
        let report = UsageReport(groups: [
            QuotaGroup(name: "Gemini Models", models: [], buckets: [
                bucket(.fiveHour, 0.9125, resetIn: 192),
                bucket(.weekly, 0.951, resetIn: 4800),
            ]),
            QuotaGroup(name: "Claude and GPT models", models: [], buckets: [
                bucket(.fiveHour, 1, resetIn: nil),
                bucket(.weekly, 1, resetIn: nil),
            ]),
        ], fetchedAt: now)
        #expect(json(DevicePayload.reading(report, at: now)) ==
            #"{"g":[{"b":[{"r":912,"t":192,"w":300},{"r":951,"t":4800,"w":10080}],"n":"Gemini"},{"b":[{"r":1000,"t":-1,"w":300},{"r":1000,"t":-1,"w":10080}],"n":"Claude/GPT"}],"v":1}"#)
    }

    /// The Codex examples in docs/protocol.md; the firmware's test_main.cpp
    /// parses the same strings.
    @Test func encodesTheCodexProtocolExamples() {
        let free = UsageReport(groups: [QuotaGroup(name: "Plan", models: [], buckets: [
            bucket(.minutes(43200), 0.89, resetIn: 41940),
        ])], fetchedAt: now)
        let clock = DeviceClock(secondsSinceMidnight: 54000, hourCycle: 12)
        #expect(json(DevicePayload.reading(free, at: now, clock: clock, source: "codex")) ==
            #"{"c":54000,"g":[{"b":[{"r":890,"t":41940,"w":43200}],"n":"Plan"}],"h":12,"s":"codex","v":1}"#)
        #expect(json(DevicePayload.absent(source: "codex", clock: clock)) ==
            #"{"c":54000,"h":12,"s":"codex","v":1,"x":1}"#)
        #expect(json(DevicePayload.absent(source: "codex")) == #"{"s":"codex","v":1,"x":1}"#)
        // Antigravity, the display's keyless source.
        #expect(json(DevicePayload.absent(source: nil)) == #"{"v":1,"x":1}"#)
    }

    @Test func clockFieldsAreAddedWhenGiven() {
        let report = UsageReport(groups: [
            QuotaGroup(name: "Gemini Models", models: [], buckets: [bucket(.fiveHour, 0.5, resetIn: 60)]),
        ], fetchedAt: now)
        let clock = DeviceClock(secondsSinceMidnight: 15 * 3600, hourCycle: 12)
        #expect(json(DevicePayload.reading(report, at: now, clock: clock)) ==
            #"{"c":54000,"g":[{"b":[{"r":500,"t":60,"w":300}],"n":"Gemini"}],"h":12,"v":1}"#)
        #expect(json(DevicePayload.failure("agy usage timed out", clock: clock)) ==
            #"{"c":54000,"e":"agy usage timed out","h":12,"v":1}"#)
    }

    @Test func sourceKeyIsAddedWhenGiven() {
        let report = UsageReport(groups: [
            QuotaGroup(name: "Plan", models: [], buckets: [bucket(.fiveHour, 0.65, resetIn: 30)]),
        ], fetchedAt: now)
        #expect(json(DevicePayload.reading(report, at: now, source: "claude")) ==
            #"{"g":[{"b":[{"r":650,"t":30,"w":300}],"n":"Plan"}],"s":"claude","v":1}"#)
        #expect(json(DevicePayload.failure("Claude Code sign-in expired", source: "claude")) ==
            #"{"e":"Claude Code sign-in expired","s":"claude","v":1}"#)
        // Antigravity's messages stay as they were.
        #expect(!json(DevicePayload.reading(report, at: now)).contains(#""s""#))
    }

    @Test func clockFollowsTimeZoneAndLocale() {
        // 20:00 UTC is 15:00 in New York (EST) and 21:00 in Berlin (CET).
        let ny = DeviceClock.at(now, timeZone: TimeZone(identifier: "America/New_York")!, locale: Locale(identifier: "en_US"))
        #expect(ny == DeviceClock(secondsSinceMidnight: 15 * 3600, hourCycle: 12))
        let berlin = DeviceClock.at(now, timeZone: TimeZone(identifier: "Europe/Berlin")!, locale: Locale(identifier: "de_DE"))
        #expect(berlin == DeviceClock(secondsSinceMidnight: 21 * 3600, hourCycle: 24))
    }

    @Test func liveFixtureFitsOneWrite() throws {
        let url = try #require(Bundle.module.url(forResource: "usage-live", withExtension: "json", subdirectory: "Fixtures"))
        let report = try UsageParser.parse(Data(contentsOf: url))
        let data = DevicePayload.reading(report, at: now)
        #expect(data.count <= DevicePayload.maxBytes)
        #expect(json(data).contains(#""n":"Gemini""#))
    }

    @Test func minutesRoundUpAndPassedResetsReadFull() {
        #expect(DevicePayload.wireBucket(bucket(.fiveHour, 0.5, resetIn: 0.5), now: now).t == 1)
        #expect(DevicePayload.wireBucket(bucket(.fiveHour, 0.5, resetIn: 61.2), now: now).t == 62)
        // A reset that has passed: full, not started.
        let passed = bucket(.fiveHour, 0.2, resetIn: -3).current(at: now)
        #expect(DevicePayload.wireBucket(passed, now: now) == .init(w: 300, r: 1000, t: -1))
    }

    @Test func remainingRoundsDown() {
        #expect(DevicePayload.wireBucket(bucket(.weekly, 0.9999, resetIn: 10), now: now).r == 999)
        #expect(DevicePayload.wireBucket(bucket(.weekly, 0, resetIn: 10), now: now).r == 0)
    }

    @Test func dropsGroupsToFit() {
        let longName = String(repeating: "x", count: 40)
        let groups = (0..<6).map { i in
            QuotaGroup(name: "\(longName)\(i)", models: [], buckets: [
                bucket(.fiveHour, 0.5, resetIn: 100), bucket(.weekly, 0.5, resetIn: 9000),
            ])
        }
        let data = DevicePayload.reading(UsageReport(groups: groups, fetchedAt: now), at: now)
        #expect(data.count <= DevicePayload.maxBytes)
        #expect(!json(data).contains(longName)) // names cut to 23 bytes
    }

    @Test func failureMessageIsCut() {
        let data = DevicePayload.failure(String(repeating: "é", count: 50)) // 2 bytes each
        #expect(json(data) == #"{"e":""# + String(repeating: "é", count: 30) + #"","v":1}"#)
    }

    @Test func brightnessIsThousandthsClamped() {
        #expect(String(decoding: DevicePayload.brightness(0.5625), as: UTF8.self) == #"{"l":563,"v":1}"#)
        #expect(String(decoding: DevicePayload.brightness(1.4), as: UTF8.self) == #"{"l":1000,"v":1}"#)
        #expect(String(decoding: DevicePayload.brightness(-0.1), as: UTF8.self) == #"{"l":0,"v":1}"#)
    }

    @Test func truncationKeepsCharactersWhole() {
        #expect(DevicePayload.truncated("ab😀cd", toBytes: 4) == "ab")
        #expect(DevicePayload.truncated("ab😀cd", toBytes: 6) == "ab😀")
        #expect(DevicePayload.truncated("short", toBytes: 23) == "short")
    }

    @Test func encodesSystemMetricsProtocolExample() {
        let metrics = SystemMetrics(
            cpuPercent: 82,
            thermalLevel: 1,
            memoryPressure: 1,
            swapIOMegabytesPerSec: 14.2,
            memoryUsedGB: 30.8,
            memoryTotalGB: 36.0,
            memoryPercent: 86,
            swapUsedGB: 5.4,
            compressedPercent: 26
        )
        let clock = DeviceClock(secondsSinceMidnight: 15 * 3600, hourCycle: 12)
        let data = DevicePayload.system(metrics, clock: clock)
        #expect(data.count <= DevicePayload.maxBytes)
        #expect(json(data) ==
            #"{"c":54000,"h":12,"m":{"cp":26,"cpu":82,"io":142,"mp":1,"pct":86,"sw":54,"th":1,"tot":360,"u":308},"v":1}"#)

        let withoutClock = DevicePayload.system(metrics)
        #expect(json(withoutClock) ==
            #"{"m":{"cp":26,"cpu":82,"io":142,"mp":1,"pct":86,"sw":54,"th":1,"tot":360,"u":308},"v":1}"#)
    }

    @Test func systemMetricsClampsOutOfRangeAndNonFinite() {
        let high = SystemMetrics(
            cpuPercent: 150,
            thermalLevel: 9,
            memoryPressure: 5,
            swapIOMegabytesPerSec: 99999.9,
            memoryUsedGB: .infinity,
            memoryTotalGB: .nan,
            memoryPercent: 200,
            swapUsedGB: -3.5,
            compressedPercent: -10
        )
        #expect(json(DevicePayload.system(high)) ==
            #"{"m":{"cp":0,"cpu":100,"io":65535,"mp":2,"pct":100,"sw":0,"th":4,"tot":0,"u":0},"v":1}"#)

        let low = SystemMetrics(
            cpuPercent: -5,
            thermalLevel: -1,
            memoryPressure: -2,
            swapIOMegabytesPerSec: -0.4,
            memoryUsedGB: 0,
            memoryTotalGB: 0,
            memoryPercent: -1,
            swapUsedGB: 0,
            compressedPercent: 120
        )
        #expect(json(DevicePayload.system(low)) ==
            #"{"m":{"cp":100,"cpu":0,"io":0,"mp":0,"pct":0,"sw":0,"th":0,"tot":0,"u":0},"v":1}"#)
    }
}
