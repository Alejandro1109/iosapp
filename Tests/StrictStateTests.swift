import XCTest
@testable import EnfoqueCore

final class StrictStateTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testBreakRequiresWaitingSixtySevenMinutes() {
        var s = StrictState()
        s.limitMode = false
        s.turnOn(now: at(0))
        XCTAssertEqual(s.phase(at: at(1)), .blocked)
        XCTAssertFalse(s.startBreak(now: at(1)))
        XCTAssertTrue(s.requestBreak(now: at(10)))
        XCTAssertEqual(s.phase(at: at(20)), .waiting(until: at(77)))
        XCTAssertFalse(s.startBreak(now: at(76)))
        XCTAssertTrue(s.shieldsOn(at: at(76)))
        XCTAssertTrue(s.startBreak(now: at(77)))
        XCTAssertEqual(s.phase(at: at(80)), .onBreak(until: at(87)))
        s.breakMinutes = 99
        XCTAssertEqual(s.clampedBreakMinutes, 15)
        XCTAssertFalse(s.shieldsOn(at: at(80)))
    }

    func testBreakEndsAndBlocksAgain() {
        var s = StrictState()
        s.limitMode = false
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
        s.limitMode = false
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
        s.limitMode = false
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
        s.limitMode = false
        s.breakMinutes = 15
        s.turnOn(now: at(0))
        s.requestBreak(now: at(0))
        s.startBreak(now: at(67))
        s.normalize(now: at(100))
        let seconds = s.blockedSeconds(on: at(0), now: at(110), calendar: calendar)
        XCTAssertEqual(seconds, (67 + 28) * 60, accuracy: 1)
        XCTAssertEqual(s.breakCount(on: at(0), calendar: calendar), 1)
    }

    private var utc: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "UTC")!
        return value
    }()

    func testLimitModeCountsUntilHitThenUnlockNeedsWait() {
        var s = StrictState()
        s.limitMode = true
        s.turnOn(now: at(0))
        XCTAssertEqual(s.phase(at: at(5), calendar: utc), .counting)
        XCTAssertFalse(s.shieldsOn(at: at(5), calendar: utc))
        XCTAssertTrue(s.markLimitHit(now: at(60), calendar: utc))
        XCTAssertEqual(s.phase(at: at(61), calendar: utc), .blocked)
        XCTAssertTrue(s.shieldsOn(at: at(61), calendar: utc))
        s.breakMinutes = 1
        XCTAssertTrue(s.requestBreak(now: at(61), calendar: utc))
        XCTAssertTrue(s.startBreak(now: at(128), calendar: utc))
        XCTAssertEqual(s.phase(at: at(128.5), calendar: utc), .onBreak(until: at(129)))
        s.normalize(now: at(130), calendar: utc)
        XCTAssertEqual(s.phase(at: at(130), calendar: utc), .blocked)
    }

    func testLimitResetsNextDay() {
        var s = StrictState()
        s.limitMode = true
        s.turnOn(now: at(0))
        s.markLimitHit(now: at(60), calendar: utc)
        let tomorrow = t0.addingTimeInterval(86_400)
        XCTAssertTrue(s.normalize(now: tomorrow, calendar: utc))
        XCTAssertEqual(s.phase(at: tomorrow, calendar: utc), .counting)
        XCTAssertNil(s.blockedSince)
    }

    func testTurningOffWhileCountingNeedsWaitButNoUnlock() {
        var s = StrictState()
        s.limitMode = true
        s.turnOn(now: at(0))
        XCTAssertTrue(s.requestBreak(now: at(1), calendar: utc))
        XCTAssertFalse(s.shieldsOn(at: at(30), calendar: utc))
        XCTAssertFalse(s.startBreak(now: at(70), calendar: utc))
        XCTAssertTrue(s.turnOff(now: at(70), calendar: utc))
    }

    func testOldSavedStateKeepsAlwaysMode() throws {
        let json = #"{"blocking":true,"breakMinutes":30,"spans":[],"breaks":[]}"#
        let s = try JSONDecoder().decode(StrictState.self, from: Data(json.utf8))
        XCTAssertTrue(s.blocking)
        XCTAssertFalse(s.limitMode)
        XCTAssertEqual(s.clampedBreakMinutes, 15)
    }

    func testEmergencyOncePerDay() {
        var s = StrictState()
        s.emergencyMinutes = 50
        XCTAssertEqual(s.clampedEmergencyMinutes, 20)
        s.emergencyMinutes = 5
        XCTAssertTrue(s.startEmergency(now: at(0), calendar: utc))
        XCTAssertTrue(s.emergencyActive(at: at(4)))
        XCTAssertFalse(s.emergencyActive(at: at(5)))
        XCTAssertFalse(s.startEmergency(now: at(60), calendar: utc))
        XCTAssertTrue(s.startEmergency(now: t0.addingTimeInterval(86_400), calendar: utc))
    }
}
