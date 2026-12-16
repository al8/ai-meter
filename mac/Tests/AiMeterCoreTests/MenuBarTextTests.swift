import Foundation
import Testing
@testable import AiMeterCore

/// The menu bar shows the 5-hour limit closest to being used up
/// (docs/mockups/menubar-label.html, "Which percent").
@Suite struct MenuBarTextTests {
    /// 2:20 PM UTC.
    private let now = Date(timeIntervalSince1970: 1_800_022_800)
    private let missing = UsageError(summary: "not set up", hint: "Install it.", offersRetry: true)
    private let failed = UsageError(summary: "timed out")

    private func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "h:mm a"
        return f.string(from: date)
    }

    /// One group's report; each limit is (window, share left, minutes until reset or nil).
    private func report(_ limits: [(QuotaWindow, Double, Double?)], group: String = "Plan",
                        extraGroup: Bool = false) -> UsageReport {
        let buckets = limits.map { w, left, reset in
            Bucket(id: "\(w)", name: w.label, window: w, remaining: left,
                   resetsAt: reset.map { now.addingTimeInterval($0 * 60) })
        }
        var groups = [QuotaGroup(name: group, models: [], buckets: buckets)]
        if extraGroup {
            groups.append(QuotaGroup(name: "Claude and GPT models", models: [], buckets: [
                Bucket(id: "x", name: "5-hour", window: .fiveHour, remaining: 0, resetsAt: now.addingTimeInterval(600)),
            ]))
        }
        return UsageReport(groups: groups, fetchedAt: now)
    }

    private func pick(_ sources: [MenuBarText.Source]) -> MenuBarReading {
        MenuBarText.reading(for: sources, at: now, time: time)
    }

    private func gemini(_ left: Double, _ reset: Double?, error: UsageError? = nil) -> MenuBarText.Source {
        .init(name: "Antigravity", report: report([(.fiveHour, left, reset), (.weekly, 0.5, 3000)],
                                                  group: "Gemini Models", extraGroup: true), error: error)
    }
    private func claude(_ left: Double, _ reset: Double?, error: UsageError? = nil) -> MenuBarText.Source {
        .init(name: "Claude Code", report: report([(.fiveHour, left, reset), (.weekly, 0.9, 5000)]), error: error)
    }
    private func codex(_ left: Double, _ reset: Double?) -> MenuBarText.Source {
        .init(name: "Codex", report: report([(.fiveHour, left, reset), (.weekly, 0.9, 5000)]), error: nil)
    }

    // MARK: The rule

    @Test func onCourseToRunOutWins() {
        // Claude: 75% used in 2 h of 5 → empty in 40 min, before its reset in 3 h.
        let r = pick([gemini(0.84, 72), claude(0.25, 180), codex(0.72, 190)])
        #expect(r.text == "25%")
        #expect(r.tooltip == "Claude Code · 5-hour: 25% left. On course to run out at 3:00 PM, before it resets at 5:20 PM.")
    }

    @Test func theSoonestToRunOutWinsAmongSeveral() {
        // Gemini: 80% used in 4 h → empty in 1 h, resets in 1 h: not before. Claude: 60% used in 1 h → empty in 40 min, resets in 4 h. Codex: 90% used in 3 h → empty in 20 min, resets in 2 h.
        let r = pick([gemini(0.2, 60), claude(0.4, 240), codex(0.1, 120)])
        #expect(r.text == "10%")
        #expect(r.tooltip.hasPrefix("Codex · 5-hour: 10% left. On course to run out at 2:40 PM"))
    }

    @Test func aLowLimitThatResetsFirstIsntOnCourse() {
        // Gemini 20% left but resets in 1 h at its pace (empty in 1 h 15 min): not on course.
        let r = pick([gemini(0.2, 60), claude(0.9, 200)])
        #expect(r.tooltip.contains("resets soonest"))
        #expect(r.text == "20%")  // soonest reset is Gemini's anyway
    }

    @Test func nothingOnCourseShowsTheSoonestReset() {
        let r = pick([gemini(0.84, 72), claude(0.9, 110), codex(0.95, 190)])
        #expect(r.text == "84%")
        #expect(r.tooltip == "Gemini · 5-hour: 84% left. Nothing is on course to run out; this one resets soonest, in 1h 12m.")
    }

    @Test func usedUpWinsAndShowsZero() {
        let r = pick([gemini(0.6, 72), claude(0.3, 110), codex(0, 45)])
        #expect(r.text == "0%")
        #expect(r.tooltip == "Codex · 5-hour: used up until it resets at 3:05 PM.")
    }

    @Test func weeklyAndOtherGroupsDontTakePart() {
        // Antigravity's Claude/GPT group is used up and every weekly is lower, but neither counts.
        let r = pick([gemini(0.9, 60)])
        #expect(r.text == "90%")
    }

    @Test func noGuardEarlyInAWindow() {
        // 3% used 5 minutes into the window: empty in 2 h 42 min, before the reset in 4 h 55 min.
        let r = pick([gemini(0.97, 295), claude(0.5, 60)])
        #expect(r.text == "97%")
        #expect(r.tooltip.contains("On course to run out"))
    }

    @Test func tiesGoToTheEarlierSource() {
        let r = pick([gemini(0.9, 100), claude(0.8, 100)])
        #expect(r.tooltip.hasPrefix("Gemini"))
    }

    @Test func windowsNotStartedCantBeOnCourseOrSoonest() {
        let r = pick([gemini(1, nil), claude(0.9, 200)])
        #expect(r.tooltip.hasPrefix("Claude Code"))
        let none = pick([gemini(1, nil), claude(1, nil)])
        #expect(none.text == "100%")
        #expect(none.tooltip == "Gemini · 5-hour: 100% left. No window has started.")
    }

    @Test func aPassedResetReadsFull() {
        // Its reset passed a minute ago: full, not started, until the next refresh.
        let r = pick([claude(0.1, -1), codex(0.8, 200)])
        #expect(r.tooltip.hasPrefix("Codex"))
    }

    @Test func codexFreeOnlyUsesItsThirtyDayLimit() {
        let free = MenuBarText.Source(name: "Codex", report: report([(.minutes(43200), 0.89, 41940)]), error: nil)
        let r = pick([.init(name: "Antigravity", report: nil, error: missing), free])
        #expect(r.text == "89%")
        #expect(r.tooltip.hasPrefix("Codex · 30-day: 89% left. On course to run out"))
        // With a 5-hour limit anywhere, the 30-day one stays out.
        #expect(pick([free, claude(0.95, 200)]).tooltip.hasPrefix("Claude Code"))
    }

    // MARK: Sources

    @Test func aFailingSourceKeepsItsLastReading() {
        let r = pick([gemini(0.2, 200, error: failed), claude(0.7, 110)])
        #expect(r.text == "20%")
        #expect(r.tooltip.hasSuffix("\nAntigravity couldn't refresh (timed out); using its last reading."))
    }

    @Test func missingSourcesAreLeftOut() {
        let r = pick([.init(name: "Antigravity", report: nil, error: missing), claude(0.4, 200)])
        #expect(r.text == "40%")
        #expect(!r.tooltip.contains("Antigravity"))
    }

    @Test func statesWithoutANumber() {
        let loading = MenuBarText.Source(name: "Claude Code", report: nil, error: nil)
        let failing = MenuBarText.Source(name: "Claude Code", report: nil, error: failed)
        let absent = MenuBarText.Source(name: "Codex", report: nil, error: missing)
        #expect(pick([loading, absent]).text == "…")
        #expect(pick([failing, absent]) == MenuBarReading(text: "?%", tooltip: "No usage yet.\nClaude Code couldn't refresh: timed out."))
        #expect(pick([absent]).text == "–")
        #expect(pick([]).text == "–")
        // One source failing with nothing read, another with a reading: the reading counts.
        #expect(pick([failing, claude(0.6, 100)]).text == "60%")
    }
}
