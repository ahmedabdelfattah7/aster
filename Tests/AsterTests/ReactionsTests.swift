@testable import AsterAnimation
@testable import AsterAwareness
@testable import AsterBehavior
import AsterCharacter
import XCTest

/// Claude / Antigravity launches and music reactions.
final class ReactionsTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func noon() -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12))!
    }

    private func engine(_ configure: (inout BehaviorConfig) -> Void = { _ in }) -> BehaviorEngine {
        var config = BehaviorConfig()
        configure(&config)
        let e = BehaviorEngine(config: config, seed: 3, now: noon())
        e.calendar = calendar
        return e
    }

    private func says(_ d: [Directive]) -> [String] {
        d.compactMap { if case .say(let s) = $0 { return s.text } else { return nil } }
    }

    private let claude = AppInfo(bundleID: "com.anthropic.claudefordesktop", name: "Claude", kind: .claude)
    private let antigravity = AppInfo(bundleID: "com.google.antigravity-ide", name: "Antigravity IDE", kind: .aiEditor)
    private let spotify = { (playing: Bool, track: String?) in
        NowPlaying(player: .spotify, isPlaying: playing, track: track, artist: "Amr Diab")
    }

    // MARK: Apps

    func testSpecialApps() {
        XCTAssertEqual(AppCatalog.special("com.anthropic.claudefordesktop"), .claude)
        XCTAssertEqual(AppCatalog.special("com.google.antigravity"), .antigravity)
        XCTAssertEqual(AppCatalog.special("com.google.antigravity-ide"), .antigravity)
        XCTAssertNil(AppCatalog.special("com.apple.dt.Xcode"))
    }

    func testOpeningClaudeAlwaysGetsAHello() {
        let e = engine()
        let out = e.handle(.appLaunched(claude), now: noon())
        XCTAssertTrue(out.contains(.burst(.sparkles)))
        XCTAssertTrue(out.contains(.flash(.love, seconds: 3)))
        XCTAssertEqual(says(out).count, 1)
        XCTAssertTrue(Lines.pool(for: .claudeOpened).contains(says(out)[0]))

        // The activation right after the launch doesn't greet twice.
        let activation = e.handle(.appActivated(claude), now: noon().addingTimeInterval(1))
        XCTAssertTrue(says(activation).isEmpty)
        XCTAssertTrue(activation.contains(.mood(.love)))
    }

    func testOpeningAntigravityMakesAsterFloat() {
        let e = engine()
        let out = e.handle(.appLaunched(antigravity), now: noon())
        XCTAssertTrue(out.contains(.perform(.levitate)))
        XCTAssertTrue(Lines.pool(for: .antigravityOpened).contains(says(out).first ?? ""))
    }

    func testSwitchingToAntigravityUsesItsOwnLines() {
        let e = engine()
        let out = e.handle(.appActivated(antigravity), now: noon())
        XCTAssertTrue(out.contains(.perform(.levitate)))
        XCTAssertTrue(Lines.pool(for: .antigravity).contains(says(out).first ?? ""), "not the generic AI-editor lines")
        XCTAssertTrue(out.contains(.wear(.glasses)), "still a code editor")
    }

    func testOtherLaunchesDontTriggerTheSpecialHello() {
        let e = engine()
        let xcode = AppInfo(bundleID: "com.apple.dt.Xcode", name: "Xcode", kind: .xcode)
        XCTAssertTrue(says(e.handle(.appLaunched(xcode), now: noon())).isEmpty)
    }

    func testLaunchReactionsStayQuietInDoNotDisturb() {
        let e = engine { $0.doNotDisturbUntil = Date.distantFuture }
        let out = e.handle(.appLaunched(antigravity), now: noon())
        XCTAssertTrue(says(out).isEmpty)
        XCTAssertFalse(out.contains(.perform(.levitate)))
    }

    // MARK: Music

    func testParsingPlayerBroadcasts() {
        let spotify = NowPlaying.parse(player: .spotify, userInfo: ["Player State": "Playing", "Name": "Tamally Maak", "Artist": "Amr Diab"])
        XCTAssertEqual(spotify, NowPlaying(player: .spotify, isPlaying: true, track: "Tamally Maak", artist: "Amr Diab"))
        let paused = NowPlaying.parse(player: .appleMusic, userInfo: ["Player State": "Paused", "Name": "X"])
        XCTAssertEqual(paused?.isPlaying, false)
        XCTAssertNil(NowPlaying.parse(player: .spotify, userInfo: ["Name": "No state"]))
        let long = NowPlaying.parse(player: .spotify, userInfo: ["Player State": "Playing", "Name": String(repeating: "a", count: 80)])
        XCTAssertEqual(long?.track?.count, 40, "long titles are shortened for the Touch Bar")
    }

    func testMusicStartsTheGroove() {
        let e = engine()
        let out = e.handle(.music(spotify(true, "Tamally Maak")), now: noon())
        XCTAssertTrue(out.contains(.groove(true)))
        XCTAssertTrue(out.contains(.wear(.headphones)))
        XCTAssertTrue(out.contains(.perform(.dance)))
        XCTAssertEqual(says(out).count, 1)
        XCTAssertFalse(says(out)[0].contains("{"), "placeholders are filled")
        XCTAssertEqual(e.nowPlaying?.track, "Tamally Maak")
    }

    func testTrackChangesDontRestartTheGroove() {
        let e = engine()
        _ = e.handle(.music(spotify(true, "Song A")), now: noon())
        let next = e.handle(.music(spotify(true, "Song B")), now: noon().addingTimeInterval(200))
        XCTAssertFalse(next.contains(.groove(true)))
        XCTAssertTrue(next.contains(.burst(.notes)))
        let same = e.handle(.music(spotify(true, "Song B")), now: noon().addingTimeInterval(210))
        XCTAssertTrue(same.isEmpty || !same.contains(.burst(.notes)), "same track again (e.g. seeking) is ignored")
    }

    func testPausingStopsTheGroove() {
        let e = engine()
        _ = e.handle(.music(spotify(true, "Song")), now: noon())
        let out = e.handle(.music(spotify(false, "Song")), now: noon().addingTimeInterval(60))
        XCTAssertTrue(out.contains(.groove(false)))
        XCTAssertTrue(out.contains(.remove(.head)), "headphones come off")
        XCTAssertNil(e.nowPlaying)
    }

    func testPauseFromTheOtherPlayerIsIgnored() {
        let e = engine()
        _ = e.handle(.music(spotify(true, "Song")), now: noon())
        let out = e.handle(.music(NowPlaying(player: .appleMusic, isPlaying: false)), now: noon().addingTimeInterval(5))
        XCTAssertFalse(out.contains(.groove(false)))
        XCTAssertNotNil(e.nowPlaying)
    }

    func testRadioWithoutTrackNamesStillGetsSensibleLines() {
        let e = engine()
        let out = e.handle(.music(NowPlaying(player: .appleMusic, isPlaying: true)), now: noon())
        for text in says(out) { XCTAssertFalse(text.contains("{"), text) }
    }

    func testMusicReactionsCanBeTurnedOff() {
        let e = engine { $0.reactToMusic = false }
        XCTAssertTrue(e.handle(.music(spotify(true, "Song")), now: noon()).isEmpty)
    }

    func testPlaceholderScanner() {
        XCTAssertEqual(BehaviorEngine.placeholders(in: "Ooh, {track} by {artist}!"), ["track", "artist"])
        XCTAssertEqual(BehaviorEngine.placeholders(in: "No placeholders"), [])
    }

    // MARK: Animation

    func testLevitateFloatsAndLands() {
        let a = Animator(stage: Stage(width: 60, height: 20))
        a.apply(.perform(.levitate))
        var maxLift = 0
        for _ in 0..<60 {
            a.update(dt: 1.0 / 12)
            maxLift = max(maxLift, a.frame().lift)
        }
        XCTAssertGreaterThanOrEqual(maxLift, 3)
        XCTAssertNil(a.currentAction)
        XCTAssertEqual(a.frame().lift, 0)
    }

    func testGroovingBobsAndSendsNotes() {
        let a = Animator(stage: Stage(width: 60, height: 20))
        a.apply(.groove(true))
        var drops = Set<Int>()
        var sawNote = false
        for _ in 0..<60 {
            a.update(dt: 1.0 / 12)
            let f = a.frame()
            drops.insert(f.bodyDrop)
            if f.particles.contains(where: { $0.glyph == .note }) { sawNote = true }
        }
        XCTAssertEqual(drops, [0, 1])
        XCTAssertTrue(sawNote)
        a.apply(.groove(false))
        XCTAssertFalse(a.isGrooving)
    }
}
