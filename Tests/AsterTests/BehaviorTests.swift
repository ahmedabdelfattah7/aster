import AsterAwareness
@testable import AsterBehavior
import AsterCharacter
import AsterStorage
import XCTest

final class BehaviorEngineTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Monday 30 Nov 2026 at the given time (UTC).
    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: hour, minute: minute))!
    }

    private func engine(at now: Date, _ configure: (inout BehaviorConfig) -> Void = { _ in }) -> BehaviorEngine {
        var config = BehaviorConfig()
        configure(&config)
        let e = BehaviorEngine(config: config, seed: 1, now: now)
        e.calendar = calendar
        return e
    }

    private func says(_ directives: [Directive]) -> [Speech] {
        directives.compactMap { if case .say(let s) = $0 { return s } else { return nil } }
    }

    private let xcode = AppInfo(bundleID: "com.apple.dt.Xcode", name: "Xcode", kind: .xcode)
    private let terminal = AppInfo(bundleID: "com.apple.Terminal", name: "Terminal", kind: .terminal)

    // MARK: Hello & quiet hours

    func testSaysHelloInTheDaytime() {
        let now = date(10)
        let out = engine(at: now).start(now: now)
        XCTAssertEqual(says(out).count, 1)
        XCTAssertTrue(out.contains(.perform(.wave)))
    }

    func testStartsAsleepDuringQuietHours() {
        let now = date(23, 30)
        let e = engine(at: now)
        let out = e.start(now: now)
        XCTAssertTrue(says(out).isEmpty)
        XCTAssertTrue(out.contains(.sleep))
        XCTAssertTrue(out.contains(.wear(.nightcap)))
        XCTAssertTrue(e.isAsleep)
    }

    func testQuietHoursTransitions() {
        let e = engine(at: date(22, 59))
        _ = e.tick(now: date(22, 59), idleSeconds: 1)
        let entering = e.tick(now: date(23, 0), idleSeconds: 1)
        XCTAssertTrue(entering.contains(.wear(.nightcap)))
        let asleep = e.tick(now: date(23, 0).addingTimeInterval(5), idleSeconds: 1)
        XCTAssertTrue(asleep.contains(.sleep))
        XCTAssertTrue(e.isAsleep)

        // Nothing unprompted during the night.
        for minute in stride(from: 0, to: 60 * 7, by: 1) {
            let out = e.tick(now: date(23, 1).addingTimeInterval(Double(minute) * 60), idleSeconds: 1)
            XCTAssertTrue(says(out).isEmpty, "spoke during quiet hours")
        }

        let morning = Calendar.current.date(byAdding: .day, value: 1, to: date(7, 0))!
        let waking = e.tick(now: morning, idleSeconds: 1)
        XCTAssertTrue(waking.contains(.wake))
        XCTAssertTrue(waking.contains(.perform(.stretch)))
        XCTAssertFalse(e.isAsleep)
    }

    func testPokingWakesAQuietHoursNapperBriefly() {
        let now = date(23, 30)
        let e = engine(at: now)
        _ = e.start(now: now)
        let out = e.interact(.poke, now: now)
        XCTAssertTrue(out.contains(.wake))
        XCTAssertEqual(says(out).count, 1, "always answers a poke")
        let later = e.tick(now: now.addingTimeInterval(30), idleSeconds: 1)
        XCTAssertTrue(later.contains(.sleep), "goes back to sleep")
    }

    // MARK: Do Not Disturb & budget

    func testDoNotDisturbSilencesUnpromptedSpeechButNotReplies() {
        let now = date(10)
        let e = engine(at: now) { $0.doNotDisturbUntil = now.addingTimeInterval(3600); $0.chattiness = 1 }
        for i in 0..<120 {
            let t = now.addingTimeInterval(Double(i) * 30)
            XCTAssertTrue(says(e.tick(now: t, idleSeconds: 1)).isEmpty)
            XCTAssertTrue(says(e.handle(.rapidSwitching(count: 9), now: t)).isEmpty)
        }
        XCTAssertEqual(says(e.interact(.nextSentence, now: now.addingTimeInterval(100))).count, 1)
    }

    func testUnpromptedSpeechIsBudgetedAndSpacedOut() {
        let now = date(10)
        let e = engine(at: now) { $0.chattiness = 0.4; $0.remindersEnabled = false }
        var times: [Date] = []
        for i in 0..<360 { // an hour of chaos: an event every 10 s
            let t = now.addingTimeInterval(Double(i) * 10)
            if !says(e.handle(.rapidSwitching(count: 8), now: t)).isEmpty { times.append(t) }
            if !says(e.tick(now: t, idleSeconds: 1)).isEmpty { times.append(t) }
        }
        XCTAssertLessThanOrEqual(times.count, 7, "budget for chattiness 0.4 is 7/hour")
        XCTAssertGreaterThan(times.count, 0)
        for (a, b) in zip(times, times.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.timeIntervalSince(a), 75, "bubbles too close together")
        }
    }

    // MARK: Awareness reactions

    func testXcodePutsOnGlassesAndGetsToWork() {
        let now = date(10)
        let e = engine(at: now)
        let out = e.handle(.appActivated(xcode), now: now)
        XCTAssertTrue(out.contains(.wear(.glasses)))
        XCTAssertTrue(out.contains(.wear(.laptop)))
        XCTAssertTrue(out.contains(.mood(.working)))
    }

    func testTerminalLooksSerious() {
        let now = date(10)
        let e = engine(at: now)
        let out = e.handle(.appActivated(terminal), now: now)
        XCTAssertTrue(out.contains(.mood(.serious)))
    }

    func testAppReactionsHaveACooldown() {
        let now = date(10)
        let e = engine(at: now) { $0.chattiness = 1 }
        var spoken = 0
        for i in 0..<10 {
            let t = now.addingTimeInterval(Double(i) * 90)
            spoken += says(e.handle(.appActivated(xcode), now: t)).count
            _ = e.handle(.appActivated(terminal), now: t + 45)
        }
        XCTAssertLessThanOrEqual(spoken, 1, "no 'Xcode!' every time you switch back")
    }

    func testYouTubeIsDisappointing() {
        let now = date(10)
        let e = engine(at: now)
        _ = e.handle(.appActivated(AppInfo(bundleID: "com.apple.Safari", name: "Safari", kind: .browser)), now: now)
        let out = e.handle(.browsing(.youtube, host: "youtube.com"), now: now.addingTimeInterval(5))
        XCTAssertTrue(out.contains(.flash(.disappointed, seconds: 3)))
        XCTAssertTrue(out.contains(.mood(.disappointed)))
    }

    func testMeetingModeIsQuiet() {
        let now = date(10)
        let e = engine(at: now)
        _ = e.handle(.appActivated(AppInfo(bundleID: "us.zoom.xos", name: "zoom", kind: .meeting)), now: now)
        XCTAssertTrue(e.isQuiet(at: now))
        XCTAssertTrue(says(e.handle(.rapidSwitching(count: 9), now: now.addingTimeInterval(200))).isEmpty)
    }

    func testFallsAsleepWhenIdleAndStretchesOnReturn() {
        let now = date(10)
        let e = engine(at: now) { $0.sleepAfterIdle = 300 }
        let out = e.handle(.userIdle(seconds: 300), now: now)
        XCTAssertTrue(out.contains(.perform(.yawn)))
        let later = e.tick(now: now.addingTimeInterval(3), idleSeconds: 303)
        XCTAssertTrue(later.contains(.sleep))
        XCTAssertTrue(e.isAsleep)

        let back = e.handle(.userReturned(afterSeconds: 900), now: now.addingTimeInterval(600))
        XCTAssertTrue(back.contains(.wake))
        XCTAssertTrue(back.contains(.perform(.stretch)))
        XCTAssertFalse(e.isAsleep)
    }

    func testLongCodingSessions() {
        let now = date(14)
        let e = engine(at: now)
        let three = e.handle(.codingMilestone(minutes: 180), now: now)
        XCTAssertEqual(says(three).count, 1)
        XCTAssertTrue(says(three)[0].text.contains("3 hours"), says(three)[0].text)

        let four = e.handle(.codingMilestone(minutes: 240), now: now.addingTimeInterval(3600))
        XCTAssertTrue(four.contains(.perform(.yawn)))
        XCTAssertTrue(e.tick(now: now.addingTimeInterval(3606), idleSeconds: 1).contains(.sleep), "naps at the desk")
        XCTAssertTrue(e.tick(now: now.addingTimeInterval(3631), idleSeconds: 1).contains(.wake))
    }

    func testTestRunsMakeItNervousThenCelebrate() {
        let now = date(11)
        let e = engine(at: now)
        let started = e.handle(.testsStarted(tool: "flutter"), now: now)
        XCTAssertTrue(started.contains(.mood(.nervous)))
        let passed = e.handle(.testsFinished(tool: "flutter", outcome: .passed), now: now.addingTimeInterval(30))
        XCTAssertTrue(passed.contains(.perform(.celebrate)))
        XCTAssertEqual(says(passed).count, 1)
        XCTAssertFalse(e.mood == .nervous)
    }

    func testFailedTestsGetAFacepalm() {
        let now = date(11)
        let e = engine(at: now)
        let out = e.handle(.testsFinished(tool: "jest", outcome: .failed), now: now)
        XCTAssertTrue(out.contains(.perform(.facepalm)))
    }

    func testUnknownTestOutcomeWaitsForAHookResult() {
        let now = date(11)
        let e = engine(at: now)
        _ = e.handle(.testsStarted(tool: "swift"), now: now)
        let finished = e.handle(.testsFinished(tool: "swift", outcome: .unknown), now: now.addingTimeInterval(20))
        XCTAssertFalse(finished.contains(.perform(.headShake)), "waits briefly")
        // The shell hook reports the real result → that wins.
        let hook = e.handle(.testsFinished(tool: "swift", outcome: .passed), now: now.addingTimeInterval(21))
        XCTAssertTrue(hook.contains(.perform(.celebrate)))
        let later = e.tick(now: now.addingTimeInterval(30), idleSeconds: 1)
        XCTAssertFalse(later.contains(.perform(.headShake)), "no double reaction")
    }

    func testCheckingOffATaskCelebrates() {
        let now = date(16)
        let e = engine(at: now)
        let out = e.handle(.taskCompleted("Finish today's Flutter task."), now: now)
        XCTAssertTrue(out.contains(.perform(.celebrate)))
        XCTAssertTrue(says(out).first?.text.contains("Flutter") ?? false)
    }

    // MARK: Interactions

    func testPokeShowsASentenceThenEscalates() {
        let now = date(10)
        let e = engine(at: now)
        e.updateNotes(NotesParser.parse("# Funny\n- One\n- Two\n- Three\n- Four\n- Five"))
        let first = e.interact(.poke, now: now)
        XCTAssertTrue(["One", "Two", "Three", "Four", "Five"].contains(says(first).first?.text ?? ""))
        var last: [Directive] = []
        for i in 1..<7 { last = e.interact(.poke, now: now.addingTimeInterval(Double(i) * 0.5)) }
        XCTAssertTrue(last.contains(.perform(.faint)), "seven pokes is too many")
    }

    func testNextReminderAndEmptyReminders() {
        let now = date(10)
        let e = engine(at: now)
        e.updateNotes(NotesParser.parse("# Reminders\n- Drink water"))
        XCTAssertEqual(says(e.interact(.nextReminder, now: now)).first, Speech("Drink water", style: .reminder))
        e.updateNotes(NotesParser.parse("# Funny\n- lol"))
        XCTAssertEqual(says(e.interact(.nextReminder, now: now)).first?.text, "No reminders in your notes. Lucky you.")
    }

    func testOneOffTimer() {
        let now = date(10)
        let e = engine(at: now)
        _ = e.interact(.remindIn(minutes: 10, text: "Check the build"), now: now)
        XCTAssertTrue(says(e.tick(now: now.addingTimeInterval(590), idleSeconds: 1)).allSatisfy { !$0.text.contains("build") })
        XCTAssertTrue(says(e.tick(now: now.addingTimeInterval(601), idleSeconds: 1)).contains { $0.text == "⏰ Check the build" })
    }

    func testSetFaceHoldsForAWhile() {
        let now = date(10)
        let e = engine(at: now)
        let out = e.interact(.setFace(.love), now: now)
        XCTAssertTrue(out.contains(.flash(.love, seconds: 10)))
        let next = e.handle(.appActivated(terminal), now: now.addingTimeInterval(2))
        XCTAssertFalse(next.contains(.mood(.serious)), "user-chosen face isn't overridden immediately")
    }

    // MARK: Reminders from notes

    func testRotatingAndScheduledReminders() {
        let now = date(10)
        let e = engine(at: now) { $0.reminderInterval = 600; $0.autonomous = false }
        e.updateNotes(NotesParser.parse("""
        # Reminders
        - Stretch
        - Water @every 30m
        - Standup @at 10:05
        """))
        var spoken: [(TimeInterval, String)] = []
        for s in stride(from: 0.0, through: 3700, by: 5) {
            for speech in says(e.tick(now: now.addingTimeInterval(s), idleSeconds: 1)) {
                spoken.append((s, speech.text))
            }
        }
        let standups = spoken.filter { $0.1 == "Standup" }
        XCTAssertEqual(standups.count, 1)
        XCTAssertGreaterThanOrEqual(standups[0].0, 300)
        XCTAssertEqual(spoken.filter { $0.1 == "Water" }.count, 2, "at ~30 and ~60 min")
        XCTAssertGreaterThanOrEqual(spoken.filter { $0.1 == "Stretch" }.count, 5, "every 10 minutes")
    }

    func testRemindersWaitWhileYouAreAway() {
        let now = date(10)
        let e = engine(at: now) { $0.reminderInterval = 600 }
        e.updateNotes(NotesParser.parse("# Reminders\n- Stretch"))
        _ = e.handle(.userIdle(seconds: 300), now: now)
        _ = e.tick(now: now.addingTimeInterval(3), idleSeconds: 303)
        XCTAssertTrue(e.isAsleep)
        XCTAssertTrue(says(e.tick(now: now.addingTimeInterval(700), idleSeconds: 700)).isEmpty, "nobody's there to read it")
    }

    func testUserReactionLinesJoinTheBuiltInOnes() {
        let now = date(10)
        let e = engine(at: now)
        e.updateNotes(NotesParser.parse("# React: xcode\n- CUSTOM LINE"))
        let lines = (0..<12).compactMap { _ in e.line(.xcode) }
        XCTAssertTrue(lines.contains("CUSTOM LINE"))
    }

    // MARK: Autonomy

    func testQuietModesOnlyAllowSubtleActions() {
        let now = date(10)
        let e = engine(at: now) { $0.doNotDisturbUntil = now.addingTimeInterval(3600) }
        for _ in 0..<200 {
            let action = e.chooseAction(now)!
            XCTAssertTrue([.lookAround, .twinkle, .nod, .phone].contains(action), "\(action) is too loud for DND")
            XCTAssertFalse(action.isBig)
        }
    }

    func testAutonomousModeOffMeansStillness() {
        let now = date(10)
        let e = engine(at: now) { $0.autonomous = false; $0.remindersEnabled = false }
        for i in 0..<600 {
            let out = e.tick(now: now.addingTimeInterval(Double(i) * 5), idleSeconds: 1)
            XCTAssertFalse(out.contains { if case .perform = $0 { return true } else { return false } })
        }
    }

    func testActivityLevelChangesHowOftenThingsHappen() {
        func count(_ level: Double) -> Int {
            let now = date(10)
            let e = engine(at: now) { $0.activityLevel = level; $0.remindersEnabled = false }
            var n = 0
            for i in 0..<(3600 / 5) {
                n += e.tick(now: now.addingTimeInterval(Double(i) * 5), idleSeconds: 1)
                    .filter { if case .perform = $0 { return true } else { return false } }.count
            }
            return n
        }
        XCTAssertGreaterThan(count(1.0), count(0.0))
    }

    func testDurationFormatting() {
        XCTAssertEqual(BehaviorEngine.formatDuration(minutes: 45), "45 min")
        XCTAssertEqual(BehaviorEngine.formatDuration(minutes: 60), "1 hour")
        XCTAssertEqual(BehaviorEngine.formatDuration(minutes: 135), "2 hours 15 min")
    }

    func testQuietHoursAcrossMidnight() {
        let q = QuietHours(start: 23 * 60, end: 7 * 60)
        XCTAssertTrue(q.contains(minute: 23 * 60 + 30))
        XCTAssertTrue(q.contains(minute: 3 * 60))
        XCTAssertFalse(q.contains(minute: 12 * 60))
        XCTAssertFalse(QuietHours(start: 600, end: 600).contains(minute: 600))
    }
}
