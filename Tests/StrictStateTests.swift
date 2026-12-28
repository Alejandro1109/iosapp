import XCTest
@testable import EnfoqueCore

final class StrictStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testBreakRequiresWaitingSixtySevenMinutes() {
        var s = StrictState()
        s.turnOn(now: at(0))
        XCTAssertEqual(s.phase(at: at(1)), .blocked)
        XCTAssertFalse(s.startBreak(now: at(1)))
        XCTAssertTrue(s.requestBreak(now: at(10)))
        XCTAssertEqual(s.phase(at: at(20)), .waiting(until: at(77)))
        XCTAssertFalse(s.startBreak(now: at(76)))
        XCTAssertTrue(s.shieldsOn(at: at(76)))
        XCTAssertTrue(s.startBreak(now: at(77)))
        XCTAssertEqual(s.phase(at: at(80)), .onBreak(until: at(87)))
        XCTAssertFalse(s.shieldsOn(at: at(80)))
    }

    func testBreakEndsAndBlocksAgain() {
        var s = StrictState()
        s.turnOn(now: at(0))
        s.requestBreak(now: at(0))
        s.startBreak(now: at(67))
        XCTAssertTrue(s.normalize(now: at(200)))
        XCTAssertEqual(s.phase(at: at(200)), .blocked)
        XCTAssertTrue(s.shieldsOn(at: at(200)))
        XCTAssertEqual(s.blockedSince, at(77))
    }

    func testReadyWindowExpires() {
        var s = StrictState()
        s.turnOn(now: at(0))
        s.requestBreak(now: at(0))
        XCTAssertEqual(s.phase(at: at(70)), .ready(until: at(77)))
        XCTAssertEqual(s.phase(at: at(78)), .blocked)
        XCTAssertFalse(s.turnOff(now: at(78)))
        XCTAssertTrue(s.normalize(now: at(78)))
        XCTAssertNil(s.requestedAt)
    }

    func testTurnOffOnlyAfterWaiting() {
        var s = StrictState()
        s.turnOn(now: at(0))
        XCTAssertFalse(s.turnOff(now: at(5)))
        s.requestBreak(now: at(5))
        XCTAssertFalse(s.turnOff(now: at(30)))
        XCTAssertTrue(s.turnOff(now: at(72)))
        XCTAssertEqual(s.phase(at: at(72)), .free)
    }

    func testBlockedTimeExcludesBreaks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var s = StrictState()
        s.breakMinutes = 30
        s.turnOn(now: at(0))
        s.requestBreak(now: at(0))
        s.startBreak(now: at(67))
        s.normalize(now: at(100))
        let seconds = s.blockedSeconds(on: at(0), now: at(110), calendar: calendar)
        XCTAssertEqual(seconds, (67 + 13) * 60, accuracy: 1)
        XCTAssertEqual(s.breakCount(on: at(0), calendar: calendar), 1)
    }
}
