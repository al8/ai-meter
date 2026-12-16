import Foundation
import Testing
@testable import AiMeterCore

/// Each source can be missing from a Mac: Antigravity not installed, Claude
/// Code never signed in, the Codex CLI not installed. Missing means an error
/// that offers Retry; the menu bar passes over such a source.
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

    // MARK: The menu bar number

    @Test func menuBarUsesAntigravityFirst() {
        let gemini = report("Gemini Models", [(.fiveHour, 0.91), (.weekly, 0.5)])
        let claude = report("Plan", [(.fiveHour, 0.4)])
        #expect(MenuBarText.text(for: [(gemini, nil), (claude, nil)], at: now) == "91%")
    }

    @Test func menuBarSkipsMissingSources() {
        let claude = report("Plan", [(.fiveHour, 0.4), (.weekly, 0.8)])
        #expect(MenuBarText.text(for: [(nil, missing), (claude, nil), (nil, nil)], at: now) == "40%")
    }

    @Test func menuBarUsesCodexFreesThirtyDayLimit() {
        let codexFree = report("Plan", [(.minutes(43200), 0.89)])
        #expect(MenuBarText.text(for: [(nil, missing), (nil, missing), (codexFree, nil)], at: now) == "89%")
    }

    @Test func menuBarStates() {
        #expect(MenuBarText.text(for: [(nil, nil), (nil, nil)], at: now) == "…")          // first read under way
        #expect(MenuBarText.text(for: [(nil, failed), (nil, nil)], at: now) == "?%")      // set up, but failing
        #expect(MenuBarText.text(for: [(nil, missing), (nil, missing)], at: now) == "–")  // nothing set up
        #expect(MenuBarText.text(for: [], at: now) == "–")
    }

    @Test func aSourceUninstalledAfterAReadStillCounts() {
        // An earlier reading with a Retry error: the source was there, so its
        // failure shows as "?%" rather than passing to the next.
        let gemini = report("Gemini Models", [(.fiveHour, 0.91)])
        let claude = report("Plan", [(.fiveHour, 0.4)])
        #expect(MenuBarText.text(for: [(gemini, missing), (claude, nil)], at: now) == "?%")
    }
}
