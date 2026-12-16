import Foundation
import Testing
@testable import AiMeterCore

/// Each source can be missing from a Mac: Antigravity not installed, Claude
/// Code never signed in, the Codex CLI not installed. Missing means an error
/// that offers Retry (the menu bar passes over such a source: MenuBarTextTests).
@Suite struct MissingSourceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func report(_ name: String, _ buckets: [(QuotaWindow, Double)]) -> UsageReport {
        UsageReport(groups: [QuotaGroup(name: name, models: [], buckets: buckets.map { window, left in
            Bucket(id: "\(window)", name: window.label, window: window, remaining: left,
                   resetsAt: now.addingTimeInterval(3600))
        })], fetchedAt: now)
    }

    private let missing = UsageError(summary: "not set up", hint: "Install it.", offersRetry: true)
    private let failed = UsageError(summary: "timed out")

    // MARK: Each provider's missing state

    @Test func antigravityNotInstalledIsMissing() async throws {
        let provider = AntigravityProvider(cli: AgyCLI(executable: nil))
        var caught: UsageError?
        do { _ = try await provider.fetchUsage() } catch { caught = error }
        let error = try #require(caught)
        #expect(error.offersRetry)
        #expect(error.hint == "Install Antigravity to see its usage.")
        #expect(SectionContent(report: nil, error: error) == .retry("Install Antigravity to see its usage."))
    }

    @Test func claudeCodeNotSignedInIsMissing() {
        let notSignedIn = ClaudeCodeProvider.keychainError(status: 44)  // errSecItemNotFound
        #expect(notSignedIn.offersRetry)
        #expect(notSignedIn.summary == "Claude Code isn't signed in")
        #expect(SectionContent(report: nil, error: notSignedIn) == .retry("Sign in to Claude Code (run `claude`) to see its usage."))
        // Denied keychain access, or `security` not answering, is a problem to fix, not a missing source.
        #expect(!ClaudeCodeProvider.keychainError(status: 51).offersRetry)
        #expect(!ClaudeCodeProvider.keychainError(status: nil).offersRetry)
    }
}
