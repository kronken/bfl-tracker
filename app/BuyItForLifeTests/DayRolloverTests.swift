import Foundation
import Testing
@testable import BuyItForLife

struct DayRolloverTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        return c
    }

    private func date(_ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    @Test func movesToTheNewDayAfterTheNight() {
        // Left on Today on the 3rd, opened at 7 on the 4th.
        #expect(DayRollover.day(selected: date(3), lastSeenToday: date(3), now: date(4, 7), calendar: calendar) == date(4))
    }

    @Test func aPickedPastDayGivesWayToANewDayToo() {
        #expect(DayRollover.day(selected: date(1), lastSeenToday: date(3), now: date(4, 7), calendar: calendar) == date(4))
    }

    @Test func sameDayKeepsWhateverIsPicked() {
        #expect(DayRollover.day(selected: date(1), lastSeenToday: date(4), now: date(4, 18), calendar: calendar) == nil)
        #expect(DayRollover.day(selected: date(4), lastSeenToday: date(4), now: date(4, 18), calendar: calendar) == nil)
    }

    @Test func aFutureDayFallsBackToToday() {
        #expect(DayRollover.day(selected: date(5), lastSeenToday: date(4), now: date(4, 9), calendar: calendar) == date(4))
    }
}
