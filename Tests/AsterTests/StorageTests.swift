@testable import AsterStorage
import XCTest

final class NotesParserTests: XCTestCase {
    let sample = """
    # My Notes

    - Remember to take a break.
    - Don't forget to review the pull request.
    - Drink some water.
    - Finish today's Flutter task.

    # Funny Sentences

    - Bro, you've been debugging for 3 hours.
    - Even the compiler needs a break.
    - That's a lot of semicolons.
    - Are we shipping this or what?

    # Motivational

    - Small progress is still progress.
    - Keep building.
    """

    func testParsesTheExampleFromTheBrief() {
        let doc = NotesParser.parse(sample)
        XCTAssertEqual(doc.items(in: .reminder).count, 4)
        XCTAssertEqual(doc.items(in: .funny).count, 4)
        XCTAssertEqual(doc.items(in: .motivational).count, 2)
        XCTAssertEqual(doc.items(in: .funny).first?.text, "Bro, you've been debugging for 3 hours.")
        XCTAssertTrue(doc.warnings.isEmpty)
    }

    func testCustomAndReactionAndTaggedHeadings() {
        let doc = NotesParser.parse("""
        # Things my cat says
        - Meow.
        # React: xcode
        - Not Xcode again.
        # Friday stuff [funny]
        - Deploy? On a Friday?
        ## Quotes
        1. Simplicity is prerequisite for reliability.
        """)
        XCTAssertEqual(doc.items.first?.category, .custom("Things my cat says"))
        XCTAssertEqual(doc.reactionLines(for: "xcode"), ["Not Xcode again."])
        XCTAssertEqual(doc.items(in: .funny).map(\.text), ["Deploy? On a Friday?"])
        XCTAssertEqual(doc.items(in: .motivational).count, 1, "ordered lists count too")
        XCTAssertFalse(doc.sayable.contains { $0.text == "Not Xcode again." }, "reaction lines aren't random chatter")
    }

    func testSchedulesAndCheckboxes() {
        let doc = NotesParser.parse("""
        # Reminders @every 2h
        - Drink water @every 30m
        - Stand-up @at 9:45 @at 5:30pm
        - Stretch
        - [ ] Ship the release
        - [x] Write tests
        - Bad one @every soon
        """)
        let items = Dictionary(uniqueKeysWithValues: doc.items.map { ($0.text, $0) })
        XCTAssertEqual(items["Drink water"]?.interval, 1800)
        XCTAssertEqual(items["Stand-up"]?.dailyAt, [9 * 60 + 45, 17 * 60 + 30])
        XCTAssertEqual(items["Stretch"]?.interval, 7200, "section interval is inherited")
        XCTAssertEqual(items["Ship the release"]?.isTask, true)
        XCTAssertEqual(items["Ship the release"]?.isDone, false)
        XCTAssertEqual(items["Write tests"]?.isDone, true)
        XCTAssertFalse(doc.sayable.contains { $0.text == "Write tests" }, "done tasks are not said")
        XCTAssertEqual(doc.warnings.count, 1)
    }

    func testIgnoresCommentsCodeAndProse() {
        let doc = NotesParser.parse("""
        # Funny
        Some paragraph text that isn't a list item.
        <!-- - hidden item -->
        <!--
        - also hidden
        -->
        ```
        - code, not a note
        ```
        -not a list item (no space)
        - Visible!
        """)
        XCTAssertEqual(doc.items.map(\.text), ["Visible!"])
    }

    func testDurationsAndTimes() {
        XCTAssertEqual(NotesParser.parseDuration("45m"), 2700)
        XCTAssertEqual(NotesParser.parseDuration("1h30m"), 5400)
        XCTAssertEqual(NotesParser.parseDuration("1.5h"), 5400)
        XCTAssertEqual(NotesParser.parseDuration("20"), 1200, "bare number = minutes")
        XCTAssertEqual(NotesParser.parseDuration("10s"), 60, "clamped to a minute")
        XCTAssertNil(NotesParser.parseDuration("soon"))
        XCTAssertEqual(NotesParser.parseTime("17:30"), 1050)
        XCTAssertEqual(NotesParser.parseTime("9am"), 540)
        XCTAssertEqual(NotesParser.parseTime("12am"), 0)
        XCTAssertEqual(NotesParser.parseTime("12:15pm"), 735)
        XCTAssertNil(NotesParser.parseTime("25:00"))
    }

    func testNewlyCompletedTasks() {
        let old = NotesParser.parse("# Todo\n- [ ] Ship it\n- [ ] Other")
        let new = NotesParser.parse("# Todo\n- [x] Ship it\n- [ ] Other")
        XCTAssertEqual(NotesDocument.newlyCompleted(old: old, new: new).map(\.text), ["Ship it"])
        XCTAssertTrue(NotesDocument.newlyCompleted(old: new, new: new).isEmpty)
    }

    func testDefaultTemplateParses() {
        let doc = NotesParser.parse(DefaultNotes.template)
        XCTAssertTrue(doc.warnings.isEmpty)
        XCTAssertGreaterThanOrEqual(doc.items(in: .reminder).count, 3)
        XCTAssertGreaterThanOrEqual(doc.items(in: .funny).count, 4)
        XCTAssertEqual(doc.reactionLines(for: "xcode").count, 1)
    }
}

final class NotesStoreTests: XCTestCase {
    func testCreatesTemplateAndReloadsOnEdit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let url = dir.appendingPathComponent("notes.md")
        let store = NotesStore(url: url)
        let changed = expectation(description: "reloaded after edit")
        store.start()
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(store.document.items.isEmpty)

        store.onChange = { _, new in
            if new.items.map(\.text) == ["Fresh line"] { changed.fulfill() }
        }
        // Atomic save (write temp + rename), like most editors do.
        try "# Funny\n- Fresh line\n".write(to: url, atomically: true, encoding: .utf8)
        wait(for: [changed], timeout: 5)
        store.stop()
        try? FileManager.default.removeItem(at: dir)
    }
}

final class SentencePickerTests: XCTestCase {
    func testNeverRepeatsWithinTheWindow() {
        var picker = SentencePicker()
        var rng = SystemRandomNumberGenerator()
        let ids = (1...6).map { "s\($0)" }
        let window = SentencePicker.window(for: ids.count)
        XCTAssertEqual(window, 3)
        var history: [String] = []
        for i in 0..<300 {
            let pick = picker.pick(from: ids, now: Date().addingTimeInterval(Double(i)), using: &rng)!
            XCTAssertFalse(history.suffix(window).contains(pick), "repeated \(pick) too soon")
            history.append(pick)
        }
        XCTAssertEqual(Set(history), Set(ids), "everything gets its turn")
    }

    func testSingleItemAndEmptyPools() {
        var picker = SentencePicker()
        var rng = SystemRandomNumberGenerator()
        XCTAssertNil(picker.pick(from: [], now: Date(), using: &rng))
        XCTAssertEqual(picker.pick(from: ["only"], now: Date(), using: &rng), "only")
        XCTAssertEqual(picker.pick(from: ["only"], now: Date(), using: &rng), "only")
    }

    func testAdaptsWhenPoolChanges() {
        var picker = SentencePicker()
        var rng = SystemRandomNumberGenerator()
        _ = picker.pick(from: ["a", "b"], now: Date(), using: &rng)
        let next = picker.pick(from: ["c"], now: Date(), using: &rng)
        XCTAssertEqual(next, "c", "a removed sentence is simply gone")
    }
}

final class SettingsTests: XCTestCase {
    func testPartialJSONFallsBackToDefaults() throws {
        let json = #"{"chattiness": 0.9, "floatingScale": 99, "unknownKey": true}"#
        let s = try JSONDecoder().decode(AsterSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.chattiness, 0.9)
        XCTAssertEqual(s.floatingScale, 7, "clamped")
        XCTAssertEqual(s.reminderIntervalMinutes, 45)
        XCTAssertTrue(s.autonomous)
        XCTAssertFalse(s.browserAwareness, "browser awareness is opt-in")
    }

    func testRoundTrip() throws {
        var s = AsterSettings()
        s.quietStart = 22 * 60
        s.doNotDisturbUntil = Date(timeIntervalSince1970: 1_800_000_000)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try dec.decode(AsterSettings.self, from: enc.encode(s)), s)
    }
}
