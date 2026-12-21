import Foundation
import Testing
@testable import AiMeterCore

/// Each state a source's panel section can be in, for any source.
@Suite struct SectionContentTests {
    private let report = UsageReport(
        groups: [QuotaGroup(name: "Plan", models: [], buckets: [
            Bucket(id: "5h", name: "5-hour", window: .fiveHour, remaining: 0.6, resetsAt: nil),
        ])],
        fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )
    private let failure = UsageError(summary: "Claude Code sign-in expired", hint: "Use Claude Code once.")
    private let missing = UsageError(summary: "Codex CLI not found",
                                     hint: "Install the Codex CLI to see Codex usage.",
                                     offersRetry: true)

    @Test func loadingBeforeTheFirstReading() {
        #expect(SectionContent(report: nil, error: nil) == .loading)
    }

    @Test func metersWhenFresh() {
        #expect(SectionContent(report: report, error: nil) == .meters(report, staleBecause: nil))
    }

    @Test func staleMetersWhenARefreshFails() {
        #expect(SectionContent(report: report, error: failure) == .meters(report, staleBecause: failure))
    }

    @Test func errorWhenNothingWasEverRead() {
        #expect(SectionContent(report: nil, error: failure) == .error(failure))
    }

    @Test func retryWithTheHintWhenAToolIsMissing() {
        #expect(SectionContent(report: nil, error: missing) == .retry("Install the Codex CLI to see Codex usage."))
    }

    @Test func retryFallsBackToTheSummaryWithoutAHint() {
        let bare = UsageError(summary: "Codex CLI not found", offersRetry: true)
        #expect(SectionContent(report: nil, error: bare) == .retry("Codex CLI not found"))
    }

    @Test func offHidesEvenAnEarlierReading() {
        #expect(SectionContent(report: report, error: failure, isOff: true) == .off)
    }

    @Test func anEarlierReadingBeatsRetry() {
        // Uninstalling the CLI after a good read keeps the numbers, marked stale.
        #expect(SectionContent(report: report, error: missing) == .meters(report, staleBecause: missing))
    }
}
