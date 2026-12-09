@testable import AsterAnimation
import AsterAwareness
@testable import AsterBehavior
import AsterCharacter
import XCTest

/// The cool-dude redesign: how he looks and how he reacts.
final class VibeTests: XCTestCase {
    private func engine() -> (BehaviorEngine, Date) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))!
        let e = BehaviorEngine(config: BehaviorConfig(), seed: 4, now: noon)
        e.calendar = cal
        return (e, noon)
    }

    private let xcode = AppInfo(bundleID: "com.apple.dt.Xcode", name: "Xcode", kind: .xcode)

    func testBugsMakeHimAnnoyedNotSad() {
        let (e, now) = engine()
        let out = e.handle(.testsFinished(tool: "flutter", outcome: .failed), now: now)
        XCTAssertTrue(out.contains(.flash(.annoyed, seconds: 4)))
        XCTAssertTrue(out.contains(.perform(.facepalm)))
    }

    func testWinsGetASmirkAndCoolCelebration() {
        let (e, now) = engine()
        let out = e.handle(.testsFinished(tool: "flutter", outcome: .passed), now: now)
        XCTAssertTrue(out.contains(.flash(.happy, seconds: 6)))
        XCTAssertTrue(out.contains(.perform(.celebrate)))
    }

    func testLongSessionsMakeHimSleepyUntilABreak() {
        let (e, now) = engine()
        _ = e.handle(.appActivated(xcode), now: now)
        XCTAssertEqual(e.mood, .working)
        _ = e.handle(.codingMilestone(minutes: 120), now: now + 60)
        XCTAssertEqual(e.mood, .sleepy)
        _ = e.handle(.userReturned(afterSeconds: 900), now: now + 2000)
        _ = e.handle(.appActivated(xcode), now: now + 2001)
        XCTAssertEqual(e.mood, .working, "a real break wakes him up")
    }

    func testNoCuteLeftovers() {
        // No blush, no party hat or confetti when celebrating: shades and finger guns.
        let a = Animator(stage: Stage(width: 40, height: 20), seed: 1)
        a.apply(.perform(.celebrate))
        for _ in 0..<20 { a.update(dt: 0.05) }
        let f = a.frame()
        XCTAssertEqual(f.outfit.eyes, .shades)
        XCTAssertEqual(f.arms, .point)
        XCTAssertNotEqual(f.outfit.head, .partyHat)
        XCTAssertEqual(f.lift, 0, "no childish jumping")
        XCTAssertFalse(f.particles.contains { [.confettiA, .confettiD].contains($0.ink) })
        for face in Face.allCases {
            let b = Animator(stage: Stage(width: 40, height: 20), seed: 2)
            b.apply(.mood(face))
            b.update(dt: 0.5)
            let pixels = SpriteRenderer.characterPixels(b.frame(), outline: false)
            XCTAssertFalse(pixels.contains { $0.ink == .blush }, "\(face) has rosy cheeks")
        }
    }

    func testShadesSlideDown() {
        let a = Animator(stage: Stage(width: 40, height: 20), seed: 1)
        a.apply(.perform(.celebrate))
        a.update(dt: 0.05)
        XCTAssertGreaterThan(a.frame().eyewearDrop, 0)
        for _ in 0..<20 { a.update(dt: 0.05) }
        XCTAssertEqual(a.frame().eyewearDrop, 0)
    }

    func testNewMovesFinishAndLookRight() {
        let a = Animator(stage: Stage(width: 40, height: 20), seed: 1)
        a.apply(.perform(.phone))
        a.update(dt: 0.1)
        XCTAssertEqual(a.frame().arms, .phone)
        let b = Animator(stage: Stage(width: 40, height: 20), seed: 1)
        b.apply(.perform(.sideEye))
        b.update(dt: 0.1)
        XCTAssertEqual(b.frame().eyes, .side)
        XCTAssertTrue(CharacterAction.tricks.contains(.phone) && CharacterAction.tricks.contains(.sideEye))
    }

    func testFirstVersionColors() {
        XCTAssertEqual(Palette.color(.body, dark: true), RGBA(hex: 0xD97757), "Claude's coral hoodie")
        XCTAssertEqual(Palette.color(.face, dark: true), Palette.coral, "the face is coral, like the first version")
        XCTAssertEqual(Palette.color(.star, dark: true), RGBA(hex: 0xF3A07B), "peach starburst")
        XCTAssertEqual(Palette.color(.shine, dark: true), RGBA(hex: 0xFFF6EC), "bright eye shine")
        XCTAssertEqual(Palette.color(.eye, dark: true), RGBA(hex: 0x2A1712), "dark brown eyes")
    }
}
