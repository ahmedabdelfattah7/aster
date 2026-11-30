@testable import AsterAwareness
import XCTest

final class AwarenessTests: XCTestCase {
    func testAppCatalog() {
        XCTAssertEqual(AppCatalog.kind(forBundleID: "com.apple.dt.Xcode"), .xcode)
        XCTAssertEqual(AppCatalog.kind(forBundleID: "com.google.android.studio"), .androidStudio)
        XCTAssertEqual(AppCatalog.kind(forBundleID: "com.jetbrains.goland"), .jetbrains)
        XCTAssertEqual(AppCatalog.kind(forBundleID: "dev.warp.Warp-Stable"), .terminal)
        XCTAssertEqual(AppCatalog.kind(forBundleID: "com.anthropic.claudefordesktop"), .claude)
        XCTAssertEqual(AppCatalog.kind(forBundleID: "com.example.whatever"), .other)
        XCTAssertTrue(AppKind.terminal.isCoding)
        XCTAssertFalse(AppKind.browser.isCoding)
    }

    func testSiteCatalog() {
        XCTAssertEqual(SiteCatalog.kind(forHost: "www.youtube.com"), .youtube)
        XCTAssertEqual(SiteCatalog.kind(forHost: "m.youtube.com"), .youtube)
        XCTAssertEqual(SiteCatalog.kind(forHost: "old.reddit.com"), .social)
        XCTAssertEqual(SiteCatalog.kind(forHost: "docs.flutter.dev"), .docs)
        XCTAssertEqual(SiteCatalog.kind(forHost: "unix.stackexchange.com"), .stackOverflow)
        XCTAssertEqual(SiteCatalog.kind(forHost: "notyoutube.com"), .other, "suffix matching respects dots")
    }

    func testTestProcessClassification() {
        XCTAssertEqual(TestRunDetector.classify(name: "flutter_tester", args: []), "flutter")
        XCTAssertEqual(TestRunDetector.classify(name: "dart", args: ["dart", "/x/flutter_tools.snapshot", "test"]), "flutter")
        XCTAssertEqual(TestRunDetector.classify(name: "dart", args: ["dart", "test"]), "dart")
        XCTAssertEqual(TestRunDetector.classify(name: "xcodebuild", args: ["xcodebuild", "-scheme", "App", "test"]), "xcodebuild")
        XCTAssertNil(TestRunDetector.classify(name: "xcodebuild", args: ["xcodebuild", "build"]))
        XCTAssertEqual(TestRunDetector.classify(name: "node", args: ["node", "node_modules/.bin/jest"]), "jest")
        XCTAssertEqual(TestRunDetector.classify(name: "python3.13", args: ["python3", "-m", "pytest"]), "pytest")
        XCTAssertEqual(TestRunDetector.classify(name: "java", args: ["java", "Gradle Test Executor 1"]), "gradle")
        XCTAssertEqual(TestRunDetector.classify(name: "cargo", args: ["cargo", "test"]), "cargo")
        XCTAssertEqual(TestRunDetector.classify(name: "xctest", args: []), "swift")
        XCTAssertNil(TestRunDetector.classify(name: "node", args: ["node", "server.js"]))
        XCTAssertNil(TestRunDetector.classify(name: "Finder", args: []))
    }

    func testProcessScanFindsNothingWeirdAndIsFast() {
        let start = Date()
        let (found, cache) = TestRunDetector.findTestProcesses(cache: [:])
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertFalse(cache.isEmpty, "can list our own processes")
        XCTAssertLessThan(elapsed, 0.5, "a scan must be cheap")
        _ = found
        // Second scan uses the cache and should be faster still.
        let s2 = Date()
        _ = TestRunDetector.findTestProcesses(cache: cache)
        XCTAssertLessThan(Date().timeIntervalSince(s2), 0.2)
    }

    func testIdleTracker() {
        var t = IdleTracker(thresholds: [90, 300])
        XCTAssertEqual(t.sample(idle: 10), [])
        XCTAssertEqual(t.sample(idle: 95), [.userIdle(seconds: 90)])
        XCTAssertEqual(t.sample(idle: 120), [], "fires once")
        XCTAssertEqual(t.sample(idle: 301), [.userIdle(seconds: 300)])
        XCTAssertEqual(t.sample(idle: 0.5), [.userReturned(afterSeconds: 301)])
        XCTAssertEqual(t.sample(idle: 1), [])
    }

    func testSessionTrackerMilestonesAndStop() {
        var s = SessionTracker()
        var now = Date(timeIntervalSince1970: 0)
        var events: [AwarenessEvent] = []
        for _ in 0..<(62 * 12) { // 62 minutes of coding, sampled every 5 s
            events += s.sample(now: now, kind: .xcode, idle: 2)
            now += 5
        }
        XCTAssertEqual(events, [.codingMilestone(minutes: 60)])
        events = []
        for _ in 0..<(16 * 12) { // 16 minutes away
            events += s.sample(now: now, kind: .browser, idle: 2)
            now += 5
        }
        XCTAssertEqual(events.count, 1)
        if case .codingStopped(let minutes) = events.first { XCTAssertGreaterThanOrEqual(minutes, 61) } else { XCTFail() }
    }

    func testIdleTimeDoesNotCountAsCoding() {
        var s = SessionTracker()
        var now = Date(timeIntervalSince1970: 0)
        for _ in 0..<100 {
            _ = s.sample(now: now, kind: .xcode, idle: 500)
            now += 5
        }
        XCTAssertEqual(s.minutes, 0)
    }

    func testRapidSwitching() {
        var s = SwitchTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        var fired: [AwarenessEvent] = []
        for i in 0..<7 { if let e = s.record(t0 + Double(i) * 2) { fired.append(e) } }
        XCTAssertEqual(fired, [.rapidSwitching(count: 7)])
        for i in 7..<20 { XCTAssertNil(s.record(t0 + Double(i) * 2), "cooldown") }
    }

    func testMomentsFireOncePerDay() {
        var m = MomentTracker()
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let morning = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 9))!
        XCTAssertEqual(m.sample(now: morning, calendar: cal, active: true, coding: false), [.moment(.morning)])
        XCTAssertEqual(m.sample(now: morning + 60, calendar: cal, active: true, coding: false), [])
        XCTAssertEqual(m.sample(now: morning + 86400, calendar: cal, active: false, coding: false), [], "only when you're there")
        XCTAssertEqual(m.sample(now: morning + 86400, calendar: cal, active: true, coding: false), [.moment(.morning)])
    }
}
