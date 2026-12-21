import Foundation
import Testing
@testable import AiMeterCore

@Suite struct ClaudeCodeTests {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    @Test func readsUsage() throws {
        let answer = """
        {"five_hour":{"utilization":35.0,"resets_at":"2026-12-10T02:40:00.123456+00:00"},
         "seven_day":{"utilization":20.5,"resets_at":"2026-12-14T09:00:00Z"},
         "seven_day_opus":null,"extra_usage":{"is_enabled":false}}
        """
        let report = try #require(ClaudeCodeUsageParser.usage(from: data(answer)))
        #expect(report.groups.count == 1)
        let plan = report.groups[0]
        #expect(plan.name == ClaudeCodeUsageParser.groupName)
        let fiveHour = try #require(plan.fiveHour)
        #expect(abs(fiveHour.remaining - 0.65) < 1e-9)
        #expect(fiveHour.resetsAt == UsageParser.parseDate("2026-12-10T02:40:00.123Z"))
        let weekly = try #require(plan.weekly)
        #expect(abs(weekly.remaining - 0.795) < 1e-9)
        #expect(weekly.resetsAt == UsageParser.parseDate("2026-12-14T09:00:00Z"))
    }

    @Test func windowNotRunningIsFullAndNotStarted() throws {
        let report = try #require(ClaudeCodeUsageParser.usage(from: data(
            #"{"five_hour":null,"seven_day":{"utilization":3,"resets_at":null}}"#)))
        let plan = report.groups[0]
        #expect(plan.fiveHour?.remaining == 1)
        #expect(plan.fiveHour?.resetsAt == nil)
        #expect(plan.fiveHour?.pace(at: Date()) == .notStarted)
        #expect(abs((plan.weekly?.remaining ?? 0) - 0.97) < 1e-9)
    }

    @Test func otherAnswersAreRejected() {
        #expect(ClaudeCodeUsageParser.usage(from: data(#"{"error":{"type":"authentication_error"}}"#)) == nil)
        #expect(ClaudeCodeUsageParser.usage(from: data("[]")) == nil)
        #expect(ClaudeCodeUsageParser.usage(from: data("not json")) == nil)
    }

    @Test func readsCredentials() throws {
        let stored = #"{"claudeAiOauth":{"accessToken":"tok-1","refreshToken":"r","expiresAt":1765400000000,"scopes":[]}}"#
        let c = try #require(ClaudeCodeUsageParser.credentials(from: data(stored + "\n")))
        #expect(c.accessToken == "tok-1")
        #expect(c.expiresAt == Date(timeIntervalSince1970: 1_765_400_000))

        // Hex-encoded, as some versions store it.
        let hex = stored.utf8.map { String(format: "%02x", $0) }.joined()
        #expect(ClaudeCodeUsageParser.credentials(from: data(hex))?.accessToken == "tok-1")

        // Fields at the top level.
        #expect(ClaudeCodeUsageParser.credentials(from: data(#"{"accessToken":"tok-2"}"#))?.accessToken == "tok-2")

        #expect(ClaudeCodeUsageParser.credentials(from: data(#"{"claudeAiOauth":{}}"#)) == nil)
        #expect(ClaudeCodeUsageParser.credentials(from: data("")) == nil)
    }

    @Test func expiryHasAMinuteOfSlack() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let soon = ClaudeCodeUsageParser.Credentials(accessToken: "t", expiresAt: now.addingTimeInterval(30))
        let later = ClaudeCodeUsageParser.Credentials(accessToken: "t", expiresAt: now.addingTimeInterval(3600))
        let unknown = ClaudeCodeUsageParser.Credentials(accessToken: "t", expiresAt: nil)
        #expect(soon.isExpired(at: now))
        #expect(!later.isExpired(at: now))
        #expect(!unknown.isExpired(at: now))
    }

    /// Stands in for `security`: leaves a file behind when it's run, and
    /// says there's no such keychain item.
    private func keychainTool() throws -> (tool: URL, ranMarker: URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tool = dir.appending(path: "security"), marker = dir.appending(path: "ran")
        try Data("#!/bin/sh\ntouch '\(marker.path)'\nexit 44\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return (tool, marker)
    }

    @Test func readsTheKeychainOnlyWhenTurnedOn() async throws {
        let (tool, marker) = try keychainTool()
        defer { try? FileManager.default.removeItem(at: tool.deletingLastPathComponent()) }

        await #expect(throws: ClaudeCodeProvider.turnedOff) {
            try await ClaudeCodeProvider(isOn: { false }, keychainTool: tool).fetchUsage()
        }
        #expect(!FileManager.default.fileExists(atPath: marker.path))

        await #expect(throws: ClaudeCodeProvider.keychainError(status: 44)) {
            try await ClaudeCodeProvider(isOn: { true }, keychainTool: tool).fetchUsage()
        }
        #expect(FileManager.default.fileExists(atPath: marker.path))
    }
}
