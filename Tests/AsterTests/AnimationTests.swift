@testable import AsterAnimation
import AsterCharacter
import XCTest

final class AnimationTests: XCTestCase {
    private func still(_ face: Face, outfit: Outfit = Outfit()) -> CharacterFrame {
        let a = Animator(stage: Stage(width: 40, height: 20), seed: 1)
        a.apply(.mood(face))
        for item in [outfit.eyes, outfit.head, outfit.hands].compactMap({ $0 }) { a.apply(.wear(item)) }
        a.update(dt: 0.5)
        var f = a.frame()
        f.particles = []
        return f
    }

    func testEveryFaceLooksDifferent() {
        var seen: [Set<ArtPixel>: Face] = [:]
        for face in Face.allCases {
            let pixels = Set(SpriteRenderer.characterPixels(still(face), outline: false))
            if let other = seen[pixels] { XCTFail("\(face) looks identical to \(other)") }
            seen[pixels] = face
        }
        XCTAssertEqual(seen.count, Face.allCases.count)
    }

    func testSpriteStaysInsideItsCell() {
        let outfits = [Outfit(), Outfit(eyes: .glasses, head: .headphones, hands: .coffee),
                       Outfit(eyes: .shades, head: .partyHat, hands: .laptop), Outfit(head: .nightcap)]
        for face in Face.allCases {
            for outfit in outfits {
                for p in SpriteRenderer.characterPixels(still(face, outfit: outfit), outline: true) {
                    XCTAssert((-2...17).contains(p.x) && (-4...15).contains(p.y), "\(face) pixel out of bounds: \(p)")
                }
            }
        }
    }

    func testMirroringFlipsTheSprite() {
        var f = still(.happy, outfit: Outfit(hands: .coffee))
        let right = SpriteRenderer.characterPixels(f, outline: false)
        f.mirrored = true
        let left = SpriteRenderer.characterPixels(f, outline: false)
        XCTAssertTrue(right.contains { $0.x == 15 && $0.ink == .cup })
        XCTAssertTrue(left.contains { $0.x == -1 && $0.ink == .cup })
    }

    func testWalkingReachesTheTarget() {
        let a = Animator(stage: Stage(width: 100, height: 20), seed: 2)
        a.apply(.walk(to: 1))
        XCTAssertTrue(a.isWalking)
        for _ in 0..<300 where a.isWalking { a.update(dt: 0.1) }
        XCTAssertFalse(a.isWalking)
        XCTAssertEqual(a.x, a.stage.maxX)
    }

    func testFlashRevertsToMood() {
        let a = Animator(stage: Stage(width: 40, height: 20))
        a.apply(.mood(.serious))
        a.apply(.flash(.surprised, seconds: 1))
        XCTAssertEqual(a.expression, .surprised)
        for _ in 0..<12 { a.update(dt: 0.1) }
        XCTAssertEqual(a.expression, .serious)
    }

    func testEveryActionFinishes() {
        for action in CharacterAction.allCases {
            let a = Animator(stage: Stage(width: 120, height: 20), seed: 4)
            a.apply(.perform(action))
            var t = 0.0
            while a.currentAction != nil && t < 30 {
                a.update(dt: 1.0 / 12)
                _ = a.frame()
                t += 1.0 / 12
            }
            XCTAssertNil(a.currentAction, "\(action) never finished")
        }
    }

    func testChaseTheBugEndsWithAnOutcome() {
        let a = Animator(stage: Stage(width: 200, height: 20), seed: 9)
        var events: [AnimatorEvent] = []
        a.onEvent = { events.append($0) }
        a.apply(.perform(.chaseBug))
        for _ in 0..<(12 * 15) { a.update(dt: 1.0 / 12) }
        XCTAssertTrue(events.contains(.bugCaught) || events.contains(.bugEscaped))
    }

    func testParticlesExpire() {
        let a = Animator(stage: Stage(width: 60, height: 20))
        a.burst(.confetti)
        XCTAssertFalse(a.frame().particles.isEmpty)
        for _ in 0..<40 { a.update(dt: 0.1) }
        XCTAssertTrue(a.frame().particles.isEmpty)
        XCTAssertFalse(a.isBusy)
    }

    func testPickUpAndDrop() {
        let a = Animator(stage: Stage(width: 80, height: 20))
        var landed = false
        a.onEvent = { if $0 == .landed { landed = true } }
        a.grab(atStageX: 20)
        XCTAssertTrue(a.isHeld)
        XCTAssertEqual(a.frame().legs, .dangle)
        a.drag(toStageX: 60)
        XCTAssertEqual(a.x, 60 - 7.5, accuracy: 0.6)
        for _ in 0..<5 { a.update(dt: 0.1) }
        XCTAssertEqual(a.release(), 0.5, accuracy: 0.01)
        for _ in 0..<20 where !landed { a.update(dt: 0.05) }
        XCTAssertTrue(landed)
    }

    func testSleepingSnoresZzz() {
        let a = Animator(stage: Stage(width: 40, height: 20))
        a.apply(.sleep)
        for _ in 0..<40 { a.update(dt: 0.1) }
        let f = a.frame()
        XCTAssertEqual(f.eyes, .closed)
        XCTAssertTrue(f.particles.contains { $0.glyph == .zSmall || $0.glyph == .zBig })
        a.apply(.perform(.dance))
        XCTAssertNil(a.currentAction, "doesn't dance in its sleep")
    }

    func testDeterministicForASeed() {
        func run() -> [CharacterFrame] {
            let a = Animator(stage: Stage(width: 80, height: 20), seed: 77)
            a.apply(.perform(.dance))
            return (0..<60).map { _ in a.update(dt: 1.0 / 12); return a.frame() }
        }
        XCTAssertEqual(run(), run())
    }

    func testNarrowStageNeverWalks() {
        let a = Animator(stage: Stage(width: 24, height: 20))
        a.apply(.perform(.wander))
        XCTAssertFalse(a.isWalking)
        a.apply(.perform(.chaseBug))
        XCTAssertFalse(a.isWalking)
    }
}
