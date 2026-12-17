import XCTest
@testable import EnfoqueCore

final class AppDataTests: XCTestCase {
    private var calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Bogota")!
        return value
    }()

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testSessionFinishesAtItsEndEvenIfOpenedLater() {
        var data = AppData()
        data.start(minutes: 25, now: date(10))
        XCTAssertFalse(data.finishIfDue(now: date(10).addingTimeInterval(60)))
        XCTAssertTrue(data.finishIfDue(now: date(11)))
        XCTAssertNil(data.active)
        XCTAssertEqual(data.focusMinutes(on: date(10), calendar: calendar), 25)
    }

    func testStoppingEarlyKeepsElapsedTime() {
        var data = AppData()
        data.start(minutes: 25, now: date(10))
        data.stop(now: date(10).addingTimeInterval(600))
        XCTAssertEqual(data.focusMinutes(on: date(10), calendar: calendar), 10)
    }

    func testStoppingWithinAMinuteRecordsNothing() {
        var data = AppData()
        data.start(minutes: 25, now: date(10))
        data.stop(now: date(10).addingTimeInterval(30))
        XCTAssertTrue(data.sessions.isEmpty)
        XCTAssertNil(data.active)
    }

    func testStreakSurvivesUntilTodayEndsAndBreaksOnGap() {
        var data = AppData()
        data.focusGoalMinutes = 30
        for day in [7, 9, 10] {
            data.sessions.append(FocusSession(start: date(day), seconds: 1800))
        }
        XCTAssertEqual(data.streak(today: date(10), calendar: calendar), 2)
        XCTAssertEqual(data.streak(today: date(11), calendar: calendar), 2)
        XCTAssertEqual(data.streak(today: date(12), calendar: calendar), 0)
    }

    func testLastDaysAreOrderedAndIncludeToday() {
        var data = AppData()
        data.usage.append(UsageEntry(date: date(10), name: "Videos", minutes: 45))
        let days = data.lastDays(7, today: date(10), calendar: calendar)
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.last?.usageMinutes, 45)
        XCTAssertTrue(days[0].day < days[6].day)
    }
}
