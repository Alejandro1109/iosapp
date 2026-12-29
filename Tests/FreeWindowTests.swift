import XCTest
@testable import EnfoqueCore

final class FreeWindowTests: XCTestCase {
    private var calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Lima")!
        return value
    }()

    // 28 de diciembre de 2026 es lunes.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testDaytimeWindowOnWeekdays() {
        var w = FreeWindow()
        w.enabled = true
        w.start = 9 * 60
        w.end = 17 * 60
        XCTAssertTrue(w.contains(date(28, 9), calendar: calendar))
        XCTAssertFalse(w.contains(date(28, 17), calendar: calendar))
        XCTAssertFalse(w.contains(date(27, 10), calendar: calendar)) // domingo
        XCTAssertEqual(w.endDate(after: date(28, 10), calendar: calendar), date(28, 17))
    }

    func testWindowUntilMidnight() {
        var w = FreeWindow()
        w.enabled = true
        w.start = 15 * 60
        w.end = 0
        XCTAssertTrue(w.contains(date(28, 15), calendar: calendar))
        XCTAssertTrue(w.contains(date(28, 23, 59), calendar: calendar))
        XCTAssertFalse(w.contains(date(29, 0), calendar: calendar))
        XCTAssertFalse(w.contains(date(28, 14, 59), calendar: calendar))
        XCTAssertEqual(w.endDate(after: date(28, 20), calendar: calendar), date(29, 0))
    }

    func testOvernightWindowBelongsToStartDay() {
        var w = FreeWindow()
        w.enabled = true
        w.start = 22 * 60
        w.end = 6 * 60
        w.days = [6] // viernes
        XCTAssertTrue(w.contains(date(25, 23), calendar: calendar))  // viernes
        XCTAssertTrue(w.contains(date(26, 5), calendar: calendar))   // sabado de madrugada
        XCTAssertFalse(w.contains(date(26, 23), calendar: calendar)) // sabado noche
        XCTAssertEqual(w.endDate(after: date(25, 23), calendar: calendar), date(26, 6))
    }

    func testDisabledAndCodeRoundTrip() {
        var w = FreeWindow()
        XCTAssertFalse(w.contains(date(28, 16), calendar: calendar))
        w.enabled = true
        w.days = [1, 7]
        XCTAssertEqual(FreeWindow(code: w.code), w)
        XCTAssertNil(FreeWindow(code: "seleccion"))
        let lock = FreeWindow.lockDefault
        XCTAssertEqual(FreeWindow(code: lock.code(prefix: "obl"), prefix: "obl"), lock)
        XCTAssertNil(FreeWindow(code: lock.code(prefix: "obl")))
    }

    func testCountingSegmentsSkipFreeTime() {
        var w = FreeWindow()
        XCTAssertEqual(w.countingSegments(weekday: 2), [0...1440])
        w.enabled = true
        w.start = 15 * 60
        w.end = 0
        XCTAssertEqual(w.countingSegments(weekday: 2), [0...900])   // lunes
        XCTAssertEqual(w.countingSegments(weekday: 1), [0...1440])  // domingo
        w.start = 9 * 60
        w.end = 17 * 60
        XCTAssertEqual(w.countingSegments(weekday: 3), [0...540, 1020...1440])
        w.start = 22 * 60
        w.end = 6 * 60
        w.days = [6]
        XCTAssertEqual(w.countingSegments(weekday: 6), [0...1320])
        XCTAssertEqual(w.countingSegments(weekday: 7), [360...1440])
    }
}
