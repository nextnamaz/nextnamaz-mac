import XCTest
@testable import NextNamazCore

final class NextNamazCoreTests: XCTestCase {
    let id = "3f1c2a9e-7b4d-4e21-9c0a-5d6e7f8a9b0c"
    let dec9: Times = ["fajr": "06:40", "sunrise": "08:40", "dhuhr": "12:06", "asr": "13:17", "maghrib": "15:30", "isha": "17:23"]

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        return calendar
    }

    func t(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    var stored: Stored { Stored(screen: id, date: "2026-12-09", fetchedAt: t(9, 9, 0), times: dec9) }

    func sched(_ now: Date) -> Schedule {
        schedule(stored, now: now, calendar: calendar)!
    }

    // MARK: the link a screen's owner pastes

    func testScreenLinks() {
        XCTAssertEqual(parseScreenLink("https://www.nextnamaz.com/tv/\(id)"), Screen(origin: "https://www.nextnamaz.com", id: id))
        XCTAssertEqual(parseScreenLink("  https://nextnamaz.com/s/\(id)/ \n"), Screen(origin: "https://nextnamaz.com", id: id))
        XCTAssertEqual(parseScreenLink("https://www.nextnamaz.com/tv/\(id)?from=qr")?.id, id)
        XCTAssertEqual(parseScreenLink(id.uppercased()), Screen(origin: "https://www.nextnamaz.com", id: id))
        XCTAssertEqual(parseScreenLink("http://localhost:3100/tv/\(id)"), Screen(origin: "http://localhost:3100", id: id))
    }

    func testLinksThatAreRefused() {
        XCTAssertNil(parseScreenLink("http://www.nextnamaz.com/tv/\(id)"), "plain http elsewhere: the id is a password")
        XCTAssertNil(parseScreenLink("https://www.nextnamaz.com/admin/\(id)"))
        XCTAssertNil(parseScreenLink("https://www.nextnamaz.com/tv/3f1c2a9e-7b4d"))
        XCTAssertNil(parseScreenLink(""))
    }

    func testTimesURL() {
        XCTAssertEqual(Screen(origin: "https://www.nextnamaz.com", id: id).timesURL.absoluteString,
                       "https://www.nextnamaz.com/api/screens/\(id)/times")
    }

    // MARK: what /api/screens/<id>/times answers

    func testTimesBody() throws {
        let body = #"{"times":{"fajr":"06:40","sunrise":"08:40","dhuhr":"12:06","asr":"13:17","maghrib":"15:30","isha":"17:23"}}"#
        XCTAssertEqual(try parseTimes(Data(body.utf8)), dec9)
    }

    func testBadTimesBodies() {
        XCTAssertThrowsError(try parseTimes(Data(#"{"times":{"fajr":"06:40","sunrise":"08:40","dhuhr":"12:06","asr":"13:17","maghrib":"15:30"}}"#.utf8)))
        XCTAssertThrowsError(try parseTimes(Data(#"{"times":{"fajr":"06:40","sunrise":"08:40","dhuhr":"12:06","asr":"1:17","maghrib":"15:30","isha":"17:23"}}"#.utf8)))
        XCTAssertThrowsError(try parseTimes(Data(#"{"error":"No such screen"}"#.utf8)))
        XCTAssertThrowsError(try parseTimes(Data("<html>502</html>".utf8)))
    }

    // MARK: the countdown and the menu

    func testNextPrayerThroughTheDay() {
        let s = sched(t(9, 14, 54, 22))
        var n = nextPrayer(s, now: t(9, 14, 54, 22))
        XCTAssertEqual([n.slot.prayer.name, countdown(to: n.slot.time, from: t(9, 14, 54, 22))], ["Maghrib", "00:36"])
        n = nextPrayer(s, now: t(9, 15, 30))
        XCTAssertEqual(n.slot.prayer.name, "Isha", "at Maghrib itself the next is Isha")
        n = nextPrayer(s, now: t(9, 7, 0))
        XCTAssertEqual(n.index, 1)
        XCTAssertEqual([n.slot.prayer.name, countdown(to: n.slot.time, from: t(9, 7, 0))], ["Sunrise", "01:40"])
        n = nextPrayer(s, now: t(9, 3, 0))
        XCTAssertEqual([n.slot.prayer.name, countdown(to: n.slot.time, from: t(9, 3, 0))], ["Fajr", "03:40"])
    }

    func testAfterIshaComesTomorrowsFajr() {
        let n = nextPrayer(sched(t(9, 20, 0)), now: t(9, 20, 0))
        XCTAssertEqual(n.index, -1)
        XCTAssertEqual([n.slot.hhmm, countdown(to: n.slot.time, from: t(9, 20, 0))], ["06:40", "10:40"])
    }

    func testMenuRows() {
        XCTAssertEqual(sched(t(9, 12, 0)).slots.map { "\($0.prayer.name) \($0.hhmm)" },
                       ["Fajr 06:40", "Sunrise 08:40", "Dhuhr 12:06", "Asr 13:17", "Maghrib 15:30", "Isha 17:23"])
    }

    func testCountdownRoundsUp() {
        XCTAssertEqual(countdown(to: t(9, 15, 30), from: t(9, 15, 27, 59)), "00:03")
        XCTAssertEqual(countdown(to: t(9, 15, 30), from: t(9, 15, 29, 1)), "00:01")
        XCTAssertEqual(countdown(to: t(9, 15, 30), from: t(9, 15, 30)), "00:00")
    }

    // MARK: reminders 20 minutes before

    func testReminders() {
        let s = sched(t(9, 12, 0))
        XCTAssertEqual(dueReminders(s, now: t(9, 15, 10, 0)).map(\.prayer.name), ["Maghrib"])
        XCTAssertEqual(dueReminders(s, now: t(9, 15, 10, 30)).map(\.prayer.name), ["Maghrib"])
        XCTAssertEqual(dueReminders(s, now: t(9, 15, 9, 0)).map(\.prayer.name), [], "not 21 minutes before")
        XCTAssertEqual(dueReminders(s, now: t(9, 15, 11, 0)).map(\.prayer.name), [], "not 19 minutes before")
        XCTAssertEqual(dueReminders(s, now: t(9, 8, 20, 0)).map(\.prayer.name), [], "no reminder for Sunrise")
        XCTAssertEqual(dueReminders(s, now: t(10, 6, 20, 0)).map(\.prayer.name), ["Fajr"], "tomorrow's Fajr after midnight")
    }

    // MARK: old or missing times

    func testOldOrMissingTimes() {
        XCTAssertNil(schedule(nil, now: t(9, 12, 0), calendar: calendar))
        XCTAssertNotNil(schedule(stored, now: t(10, 0, 30), calendar: calendar), "fetched yesterday still shows")
        XCTAssertNotNil(schedule(stored, now: t(12, 9, 0), calendar: calendar), "three days old still shows")
        XCTAssertNil(schedule(stored, now: t(13, 9, 0), calendar: calendar), "four days old is too old")
    }

    func testDayKey() {
        XCTAssertEqual(dayKey(t(9, 23, 59), calendar: calendar), "2026-12-09")
        XCTAssertEqual(dayKey(t(10, 0, 1), calendar: calendar), "2026-12-10")
    }

    func testStoredSurvivesARoundTrip() throws {
        let data = try JSONEncoder().encode(stored)
        XCTAssertEqual(try JSONDecoder().decode(Stored.self, from: data), stored)
    }
}
