@testable import AsterAlerts
import XCTest

final class AlertsTests: XCTestCase {
    private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func bundledConfig() throws -> AlertsConfig {
        let data = try Data(contentsOf: repoRoot.appendingPathComponent("Support/defaults/alerts.json"))
        return try JSONDecoder().decode(AlertsConfig.self, from: data)
    }

    /// A real-world daily schedule (Cairo time) with neutral labels.
    private func fixture() throws -> AlertsConfig {
        try config("""
        {"timezone": "Africa/Cairo", "repeatEveryMinutes": 15, "maxRepeats": 4, "alerts": [
          {"id": "meds-heads-up", "label": "Heads-up", "time": ["09:50", "21:50"], "priority": 2, "group": "meds"},
          {"id": "meds-morning", "label": "Dose 1", "time": "10:00", "priority": 3, "group": "meds"},
          {"id": "meds-afternoon", "label": "Dose 2", "time": "15:00", "priority": 3, "group": "meds"},
          {"id": "meds-evening", "label": "Dose 3", "time": "22:00", "priority": 3, "group": "meds"},
          {"id": "arrived-at-work", "label": "At work?", "every": 60, "from": "08:00", "to": "12:00",
           "days": ["sun", "mon", "tue", "wed", "thu"], "doneEndsDay": true, "priority": 1},
          {"id": "water", "label": "Water", "every": 15, "from": "09:00", "to": "22:00"}
        ]}
        """)
    }

    private func config(_ json: String) throws -> AlertsConfig {
        try JSONDecoder().decode(AlertsConfig.self, from: Data(json.utf8))
    }

    private let cairo: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Africa/Cairo")!
        return c
    }()

    /// A date in Cairo time. 30 Nov 2026 is a Monday.
    private func cairoTime(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        cairo.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func hm(_ d: Date) -> String {
        let c = cairo.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }

    // MARK: Config files

    func testBundledAlertsFileLoadsCleanly() throws {
        let c = try bundledConfig()
        XCTAssertEqual(c.warnings, [])
        XCTAssertEqual(c.timezone, .current, "no timezone key = the Mac's timezone")
        XCTAssertEqual(c.alerts.count, 6)
        XCTAssertEqual(c.repeatEveryMinutes, 15)
        XCTAssertEqual(c.maxRepeats, 4)
        XCTAssertEqual(c.rotatePhrasesEverySeconds, 60)
        XCTAssertEqual(c.alerts.first { $0.id == "meds-heads-up" }?.minutesOfDay, [9 * 60 + 50, 21 * 60 + 50])
    }

    func testBundledPhrasesFileMeetsTheBrief() throws {
        let data = try Data(contentsOf: repoRoot.appendingPathComponent("Support/defaults/phrases.json"))
        let phrases = try JSONDecoder().decode(PhrasesFile.self, from: data).phrases
        XCTAssertEqual(phrases.count, 80)
        XCTAssertEqual(Set(phrases.map(\.text)).count, 80, "no repeats")
        for p in phrases { XCTAssertLessThan(p.text.count, 35, "too long for the Touch Bar: \(p.text)") }
        let byCategory = Dictionary(grouping: phrases, by: { $0.category ?? "" }).mapValues(\.count)
        XCTAssertEqual(byCategory, ["motivation": 16, "focus": 16, "rest": 16, "humor": 16, "calm": 16])
    }

    func testBadAlertsAreSkippedWithAWarning() throws {
        let c = try config("""
        {"timezone": "Mars/Base", "alerts": [
          {"id": "ok", "label": "Fine", "time": "08:00"},
          {"id": "bad-time", "label": "Nope", "time": "25:99"},
          {"id": "no-schedule", "label": "Nope"},
          {"id": "bad-day", "label": "Nope", "time": "08:00", "days": ["funday"]},
          {"id": "ok", "label": "Duplicate", "time": "09:00"},
          {"label": "Plain strings work too", "every": 30, "from": "10:00", "to": "11:00", "days": ["Sunday", "fri"]}
        ]}
        """)
        XCTAssertEqual(c.alerts.map(\.id), ["ok", "Plain strings work too"])
        XCTAssertEqual(c.warnings.count, 5)
        XCTAssertEqual(c.alerts[1].weekdays, [1, 6])
        XCTAssertEqual(c.alerts[1].minutesOfDay, [600, 630, 660], "`to` is inclusive")
    }

    func testPhrasesAcceptPlainStrings() throws {
        let file = try JSONDecoder().decode(PhrasesFile.self, from: Data(#"{"phrases": ["a", {"text": "b"}]}"#.utf8))
        XCTAssertEqual(file.phrases.map(\.text), ["a", "b"])
    }

    // MARK: Schedule

    func testWaterEveryFifteenMinutesNineToTen() throws {
        let s = AlertSchedule(config: try fixture())
        let water = s.config.alerts.first { $0.id == "water" }!
        let today = s.occurrences(of: water, in: cairoTime(30, 0)...cairoTime(30, 23, 59))
        XCTAssertEqual(today.count, 53)
        XCTAssertEqual(hm(today.first!), "09:00")
        XCTAssertEqual(hm(today.last!), "22:00")
    }

    func testArrivedAtWorkOnlySundayToThursday() throws {
        let s = AlertSchedule(config: try fixture())
        let work = s.config.alerts.first { $0.id == "arrived-at-work" }!
        XCTAssertEqual(s.occurrences(of: work, in: cairoTime(30, 0)...cairoTime(30, 23)).map(hm),
                       ["08:00", "09:00", "10:00", "11:00", "12:00"], "Monday")
        XCTAssertEqual(s.occurrences(of: work, in: cairoTime(4, 0, month: 12)...cairoTime(4, 23, month: 12)), [], "Friday")
        XCTAssertEqual(s.occurrences(of: work, in: cairoTime(5, 0, month: 12)...cairoTime(5, 23, month: 12)), [], "Saturday")
    }

    func testDoseRepeatsFourTimesThenStops() throws {
        let s = AlertSchedule(config: try fixture())
        let dose = s.config.alerts.first { $0.id == "meds-morning" }!
        let inst = s.instance(of: dose, at: cairoTime(30, 10))
        XCTAssertEqual(inst.shows.map(hm), ["10:00", "10:15", "10:30", "10:45", "11:00"])
        XCTAssertEqual(hm(inst.end), "11:15")
    }

    func testHeadsUpNeverCarriesIntoTheDose() throws {
        let s = AlertSchedule(config: try fixture())
        let headsUp = s.config.alerts.first { $0.id == "meds-heads-up" }!
        let inst = s.instance(of: headsUp, at: cairoTime(30, 21, 50))
        XCTAssertEqual(inst.shows.map(hm), ["21:50"])
        XCTAssertEqual(hm(inst.end), "22:00", "the 22:00 dose replaces it")
    }

    func testRepeatsStopBeforeTheNextDoseInTheGroup() throws {
        let c = try config("""
        {"repeatEveryMinutes": 15, "maxRepeats": 4, "alerts": [
          {"id": "a", "label": "A", "time": "10:00", "group": "meds"},
          {"id": "b", "label": "B", "time": "10:30", "group": "meds"}
        ]}
        """)
        let s = AlertSchedule(config: c)
        let a = s.instance(of: c.alerts[0], at: cairoTime(30, 10))
        XCTAssertEqual(a.shows.map(hm), ["10:00", "10:15"])
        XCTAssertEqual(hm(a.end), "10:30")
    }

    func testWaterReplacesItselfInsteadOfStacking() throws {
        let s = AlertSchedule(config: try fixture())
        let water = s.config.alerts.first { $0.id == "water" }!
        let inst = s.instance(of: water, at: cairoTime(30, 9))
        XCTAssertEqual(inst.shows.map(hm), ["09:00"])
        XCTAssertEqual(hm(inst.end), "09:15")
        let active = s.activeInstances(at: cairoTime(30, 9, 20), state: AlertState()).filter { $0.alert.id == "water" }
        XCTAssertEqual(active.map { hm($0.start) }, ["09:15"], "only one water alert at a time")
    }

    func testMedsOutrankWaterOnTheTouchBar() throws {
        let s = AlertSchedule(config: try fixture())
        let active = s.activeInstances(at: cairoTime(30, 10, 1), state: AlertState())
        XCTAssertEqual(active.first?.alert.id, "meds-morning")
        XCTAssertTrue(active.contains { $0.alert.id == "water" })
    }

    func testTimezoneIsCairoNotTheMacs() throws {
        let s = AlertSchedule(config: try fixture())
        let water = s.config.alerts.first { $0.id == "water" }!
        // 07:00 UTC on 30 Nov = 09:00 in Cairo (UTC+2 in winter).
        let utcSeven = Date(timeIntervalSince1970: 1_796_022_000) // 2026-11-30T07:00:00Z
        XCTAssertEqual(s.occurrences(of: water, in: utcSeven.addingTimeInterval(-60)...utcSeven), [utcSeven])
    }

    // MARK: Tracker

    func testTrackerShowsEachSlotOnceAndDoneStopsIt() throws {
        let tracker = AlertTracker(config: try config("""
        {"alerts": [{"id": "dose", "label": "Dose", "time": "10:00"}]}
        """))
        var shows: [(String, Int)] = []
        var t = cairoTime(30, 9, 59)
        while t < cairoTime(30, 10, 40) {
            for (inst, index) in tracker.tick(now: t) { shows.append((hm(t), index)) ; _ = inst }
            t += 20
        }
        XCTAssertEqual(shows.map(\.1), [0, 1, 2])
        XCTAssertEqual(shows.map(\.0), ["10:00", "10:15", "10:30"])
        XCTAssertNotNil(tracker.top)

        tracker.dismiss(now: cairoTime(30, 10, 40))
        XCTAssertNil(tracker.top)
        XCTAssertTrue(tracker.tick(now: cairoTime(30, 10, 45)).isEmpty, "no re-appearance after Done")
        XCTAssertNil(tracker.top)
    }

    func testOneMinuteRepeatsTickedEverySecond() throws {
        let tracker = AlertTracker(config: try config("""
        {"repeatEveryMinutes": 1, "maxRepeats": 2,
         "alerts": [{"id": "test-dose", "label": "Test", "time": "23:02", "priority": 3}]}
        """))
        var shows: [(String, Int)] = []
        var t = cairoTime(30, 23, 1) + 50.3
        while t < cairoTime(30, 23, 6) {
            for (_, index) in tracker.tick(now: t) { shows.append((hm(t), index)) }
            t += 1
        }
        XCTAssertEqual(shows.map(\.0), ["23:02", "23:03", "23:04"])
        XCTAssertEqual(shows.map(\.1), [0, 1, 2])
    }

    func testCatchUpAfterSleepShowsOnceNotEveryMissedSlot() throws {
        let tracker = AlertTracker(config: try config("""
        {"alerts": [{"id": "dose", "label": "Dose", "time": "10:00"}]}
        """))
        _ = tracker.tick(now: cairoTime(30, 9, 0))
        let due = tracker.tick(now: cairoTime(30, 10, 37)) // Mac was asleep at 10:00
        XCTAssertEqual(due.map(\.1), [2])
        XCTAssertTrue(tracker.tick(now: cairoTime(30, 10, 38)).isEmpty)
        XCTAssertTrue(tracker.tick(now: cairoTime(30, 12, 0)).isEmpty, "gone after its window")
        XCTAssertNil(tracker.top)
    }

    func testDoneEndsTheDayForArrivedAtWork() throws {
        let tracker = AlertTracker(config: try fixture())
        let monday8 = cairoTime(30, 8, 0)
        XCTAssertTrue(tracker.tick(now: monday8).contains { $0.0.alert.id == "arrived-at-work" })
        tracker.dismiss(key: tracker.active.first { $0.alert.id == "arrived-at-work" }!.key, now: monday8 + 60)
        for hour in 9...12 {
            XCTAssertFalse(tracker.tick(now: cairoTime(30, hour)).contains { $0.0.alert.id == "arrived-at-work" },
                           "nagged again at \(hour):00")
        }
        let tuesday8 = cairoTime(1, 8, 0, month: 12)
        XCTAssertTrue(tracker.tick(now: tuesday8).contains { $0.0.alert.id == "arrived-at-work" }, "back the next day")
    }

    func testStateSurvivesARestart() throws {
        let c = try fixture()
        let first = AlertTracker(config: c)
        _ = first.tick(now: cairoTime(30, 10))
        first.dismiss(key: first.active.first { $0.alert.id == "meds-morning" }!.key, now: cairoTime(30, 10, 2))
        let restarted = AlertTracker(config: c, state: first.state)
        let due = restarted.tick(now: cairoTime(30, 10, 5))
        XCTAssertFalse(due.contains { $0.0.alert.id == "meds-morning" }, "a dismissed dose stays dismissed")
    }

    func testDisabledAlertsNeverFire() throws {
        let tracker = AlertTracker(config: try config("""
        {"alerts": [{"id": "x", "label": "X", "time": "10:00", "enabled": false}]}
        """))
        XCTAssertTrue(tracker.tick(now: cairoTime(30, 10)).isEmpty)
    }

    // MARK: Phrases

    func testPhraseDeckCyclesWithoutRepeats() {
        var deck = PhraseDeck()
        var rng = SystemRandomNumberGenerator()
        let phrases = (1...10).map { "p\($0)" }
        var seen: [String] = []
        for _ in 0..<30 { seen.append(deck.next(from: phrases, using: &rng)!) }
        XCTAssertEqual(Set(seen.prefix(10)), Set(phrases), "everything once per round")
        for (a, b) in zip(seen, seen.dropFirst()) { XCTAssertNotEqual(a, b) }
        XCTAssertNil(deck.next(from: [], using: &rng))
    }
}
