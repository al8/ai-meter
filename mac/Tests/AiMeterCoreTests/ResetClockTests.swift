import Foundation
import Testing
@testable import AiMeterCore

/// The popover's reset time beside a countdown: within 12 hours, on the
/// Mac's 12- or 24-hour clock.
@Suite struct ResetClockTests {
    private let utc = TimeZone(identifier: "UTC")!
    /// 2:20 PM UTC.
    private let now = Date(timeIntervalSince1970: 1_800_022_800)

    /// Spaces normalized: macOS puts a narrow no-break space before AM/PM.
    private func clock(_ minutes: Double, _ locale: String = "en_US") -> String? {
        Format.resetClock(now.addingTimeInterval(minutes * 60), now: now,
                          locale: Locale(identifier: locale), timeZone: utc)?
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func twelveHourClockHasAMOrPM() {
        #expect(clock(175) == "5:15 PM")   // 2h 55m from 2:20 PM
        #expect(clock(600) == "12:20 AM")  // 10 hours on
    }

    @Test func twentyFourHourClock() {
        #expect(clock(175, "en_GB") == "17:15")
        #expect(clock(175, "de_DE") == "17:15")
    }

    @Test func onlyWithinTwelveHours() {
        #expect(clock(12 * 60 - 1) != nil)
        #expect(clock(12 * 60) == nil)
        #expect(clock(5 * 24 * 60) == nil)  // a weekly reset days away
        #expect(clock(-1) == nil)            // already passed
    }
}
