import Foundation
import Testing
@testable import AiMeterCore

/// Each state of the Codex source, from the CLI through the provider to what
/// the panel shows. Fake `codex` scripts stand in for the real CLI.
@Suite struct CodexStateTests {
    private static let freeReply =
        #"{"id":1,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":11,"windowDurationMins":43200,"resetsAt":1799908994},"secondary":null,"planType":"free"}}}"#

    /// Writes a shell script named `codex` in a fresh temporary folder.
    private func fakeCodex(_ body: String, executable: Bool = true) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("aimeter-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("codex")
        try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644],
                                              ofItemAtPath: url.path)
        return url
    }

    /// Answers like `codex app-server`: checks the arguments and the three
    /// requests, prints `lines`, then waits for stdin to close.
    private func answering(_ lines: [String]) throws -> URL {
        let echoes = lines.map { "echo '\($0)'" }.joined(separator: "\n")
        return try fakeCodex("""
        [ "$1" = "app-server" ] || { echo "wrong arguments: $*" >&2; exit 2; }
        read -r first; read -r second; read -r third
        case "$first" in *'"initialize"'*) ;; *) echo "no initialize" >&2; exit 3;; esac
        case "$third" in *account/rateLimits/read*) ;; *) echo "no rate limit request" >&2; exit 3;; esac
        \(echoes)
        cat > /dev/null
        """)
    }

    private func provider(_ executable: URL?, timeout: TimeInterval = 10) -> CodexProvider {
        CodexProvider(makeCLI: { CodexCLI(executable: executable, timeout: timeout) })
    }

    /// The provider's error, or nil if it read usage.
    private func providerError(_ executable: URL?, timeout: TimeInterval = 10) async -> UsageError? {
        do {
            _ = try await provider(executable, timeout: timeout).fetchUsage()
            return nil
        } catch {
            return error
        }
    }

    // MARK: Missing CLI: the empty state with Retry

    @Test func missingCLIShowsInstallHintWithRetry() async throws {
        await #expect(throws: CodexError.notInstalled) { try await CodexCLI(executable: nil).fetchUsage() }

        let error = try #require(await providerError(nil))
        #expect(error.summary == "Codex CLI not found")
        #expect(error.hint == "Install the Codex CLI to see Codex usage.")
        #expect(error.offersRetry)
        #expect(SectionContent(report: nil, error: error) == .retry("Install the Codex CLI to see Codex usage."))
    }

    @Test func aCodexThatWontLaunchCountsAsMissing() async throws {
        let notExecutable = try fakeCodex("exit 0", executable: false)
        await #expect(throws: CodexError.notInstalled) { try await CodexCLI(executable: notExecutable).fetchUsage() }
        #expect(try #require(await providerError(notExecutable)).offersRetry)
    }

    // MARK: Answered

    @Test func readsUsageFromTheAppServer() async throws {
        let codex = try answering([Self.freeReply])
        let report = try await provider(codex).fetchUsage()
        let bucket = try #require(report.groups.first?.buckets.first)
        #expect(bucket.window == .minutes(43200))
        #expect(abs(bucket.remaining - 0.89) < 1e-9)
        #expect(SectionContent(report: report, error: nil) == .meters(report, staleBecause: nil))
    }

    @Test func readsAPaidPlanFromTheAppServer() async throws {
        let paid = #"{"id":1,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":42,"windowDurationMins":300,"resetsAt":1800009000},"secondary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1800302400},"planType":"plus"}}}"#
        let report = try await provider(try answering([paid])).fetchUsage()
        let plan = try #require(report.groups.first)
        #expect(plan.buckets.map(\.window) == [.fiveHour, .weekly])
        #expect(abs((plan.fiveHour?.remaining ?? 0) - 0.58) < 1e-9)
        #expect(abs((plan.weekly?.remaining ?? 0) - 0.95) < 1e-9)
        #expect(SectionContent(report: report, error: nil) == .meters(report, staleBecause: nil))
    }

    @Test func aPlanChangeBetweenReadsShowsTheNewWindows() async throws {
        // Free, then upgraded: the next read replaces the 30-day bar with
        // 5-hour and weekly ones. The provider keeps nothing between reads.
        let free = try await provider(try answering([Self.freeReply])).fetchUsage()
        #expect(free.groups[0].buckets.map(\.window) == [.minutes(43200)])
        let paid = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":1,"windowDurationMins":300,"resetsAt":1800009000},"secondary":{"usedPercent":1,"windowDurationMins":10080,"resetsAt":1800302400}}}}"#
        let upgraded = try await provider(try answering([paid])).fetchUsage()
        #expect(upgraded.groups[0].buckets.map(\.window) == [.fiveHour, .weekly])
        #expect(upgraded.groups[0].id == free.groups[0].id)  // the panel keeps its selection
    }

    @Test func skipsOtherMessagesBeforeTheReply() async throws {
        let codex = try answering([
            #"{"id":0,"result":{"userAgent":"codex"}}"#,
            #"{"method":"remoteControl/status/changed","params":{}}"#,
            Self.freeReply,
        ])
        let report = try await CodexCLI(executable: codex).fetchUsage()
        #expect(report.groups.first?.buckets.count == 1)
    }

    // MARK: Failed: an error with a hint, no Retry

    @Test func refusedWhenCodexAnswersWithAnError() async throws {
        let codex = try answering([#"{"id":1,"error":{"code":-32600,"message":"Not signed in"}}"#])
        await #expect(throws: CodexError.refused("Not signed in")) { try await CodexCLI(executable: codex).fetchUsage() }

        let error = try #require(await providerError(codex))
        #expect(error.summary == "Not signed in")
        #expect(error.hint?.contains("codex login status") == true)
        #expect(!error.offersRetry)
        #expect(SectionContent(report: nil, error: error) == .error(error))
    }

    @Test func failedWhenCodexExitsWithAnError() async throws {
        let codex = try fakeCodex(#"echo "error: not logged in" >&2; exit 1"#)
        await #expect(throws: CodexError.failed(status: 1, message: "error: not logged in")) {
            try await CodexCLI(executable: codex).fetchUsage()
        }
        let error = try #require(await providerError(codex))
        #expect(error.summary == "error: not logged in")
        #expect(!error.offersRetry)
    }

    @Test func failedWhenCodexEndsWithoutAnswering() async throws {
        let codex = try fakeCodex(#"echo '{"id":0,"result":{}}'; exit 0"#)
        await #expect(throws: CodexError.failed(status: 0, message: "")) { try await CodexCLI(executable: codex).fetchUsage() }
        #expect(try #require(await providerError(codex)).summary == "codex exited with status 0")
    }

    @Test func unreadableWhenTheReplyHasNoLimits() async throws {
        let codex = try answering([#"{"id":1,"result":{}}"#])
        await #expect(throws: CodexError.unreadable("no rate limits in the answer")) {
            try await CodexCLI(executable: codex).fetchUsage()
        }
        let error = try #require(await providerError(codex))
        #expect(error.summary == "Couldn't read Codex's answer: no rate limits in the answer")
        #expect(!error.offersRetry)
    }

    @Test func timedOutWhenCodexNeverAnswers() async throws {
        let codex = try fakeCodex("exec sleep 30")
        let started = Date()
        await #expect(throws: CodexError.timedOut) { try await CodexCLI(executable: codex, timeout: 1).fetchUsage() }
        #expect(Date().timeIntervalSince(started) < 10)

        let error = try #require(await providerError(codex, timeout: 1))
        #expect(error.summary == "Codex took too long to answer")
        #expect(!error.offersRetry)
    }

    // MARK: Desk display

    @Test func codexGoesToTheDisplay() {
        #expect(CodexProvider().showsOnDisplay)
        #expect(CodexProvider().deviceSource == "codex")
        #expect(ClaudeCodeProvider().showsOnDisplay)
        #expect(AntigravityProvider().showsOnDisplay)
    }
}
