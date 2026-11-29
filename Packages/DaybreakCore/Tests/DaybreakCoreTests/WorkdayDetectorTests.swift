import XCTest
@testable import DaybreakCore

final class WorkdayDetectorTests: XCTestCase {
    let sessions = ClaudeReader(root: ClaudeReaderTests.root).readSessions()
    /// Fixture times are UTC; test in UTC so results don't depend on the machine's time zone.
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    var detector: WorkdayDetector { WorkdayDetector(dayStartHour: 5, calendar: utc) }

    func ids(_ workday: Workday?) -> [String] { workday?.sessions.map { String($0.id.prefix(4)) } ?? [] }
    func at(_ iso: String) -> Date { Timestamps.parse(iso)! }

    func testLastWorkdayIncludesLateNightAndExcludesOlderDays() throws {
        let day = try XCTUnwrap(detector.lastWorkday(in: sessions))
        // 3333 worked until 00:30, before 5 am, so it's still the 27th; 6666 was the 25th.
        XCTAssertEqual(ids(day), ["3333", "5555", "1111", "2222", "4444"])
        XCTAssertEqual(day.start, at("2026-11-27T06:02:00.000Z"))
        XCTAssertEqual(day.end, at("2026-11-28T00:30:00.000Z"))
    }

    func testDayStartingAtMidnightSplitsTheLateNight() throws {
        var midnight = detector
        midnight.dayStartHour = 0
        XCTAssertEqual(ids(midnight.lastWorkday(in: sessions)), ["3333"]) // only its 00:30 activity is on the 28th
    }

    func testDayStartBoundary() {
        XCTAssertEqual(detector.dayStart(of: at("2026-11-28T04:59:00.000Z")), at("2026-11-27T05:00:00.000Z"))
        XCTAssertEqual(detector.dayStart(of: at("2026-11-28T05:00:00.000Z")), at("2026-11-28T05:00:00.000Z"))
    }

    func testBeforeLooksFurtherBack() throws {
        let day = try XCTUnwrap(detector.lastWorkday(in: sessions, before: at("2026-11-26T00:00:00.000Z")))
        XCTAssertEqual(ids(day), ["6666"]) // the long-runner's 1 Nov activity is a different day
    }

    func testMorningOffersYesterday() throws {
        let day = try XCTUnwrap(detector.workdayToResume(in: sessions, now: at("2026-11-28T08:30:00.000Z")))
        XCTAssertEqual(ids(day), ["3333", "5555", "1111", "2222", "4444"])
    }

    func testStillTheSameDayOffersTheOneBefore() throws {
        // 02:00 is still the 27th (before 5 am), and the 27th has activity: offer the day before it.
        let day = try XCTUnwrap(detector.workdayToResume(in: sessions, now: at("2026-11-28T02:00:00.000Z")))
        XCTAssertEqual(ids(day), ["6666"])
    }

    func testNoSessions() {
        XCTAssertNil(detector.lastWorkday(in: []))
        XCTAssertNil(detector.workdayToResume(in: []))
    }
}
