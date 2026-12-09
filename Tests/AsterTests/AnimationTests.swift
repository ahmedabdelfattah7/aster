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
                let d = SpriteRenderer.defaultDetail
                for p in SpriteRenderer.characterPixels(still(face, outfit: outfit), outline: true) {
                    XCTAssert((-2 * d..<17 * d).contains(p.x) && (-3 * d..<15 * d).contains(p.y),
                              "\(face) pixel out of bounds: \(p)")
                }
            }
        }
    }

    func testMirroringFlipsTheSprite() {
        var f = still(.happy, outfit: Outfit(hands: .coffee))
        let right = SpriteRenderer.characterPixels(f, outline: false)
        f.mirrored = true
        let left = SpriteRenderer.characterPixels(f, outline: false)
        let d = SpriteRenderer.defaultDetail
        XCTAssertTrue(right.contains { $0.x >= 14 * d && $0.ink == .cup }, "can in his right hand")
        XCTAssertTrue(left.contains { $0.x < 1 * d && $0.ink == .cup }, "…and in his left when facing left")
        // A mirrored sprite is the exact reflection of the original.
        let width = SpriteRenderer.size * d
        XCTAssertEqual(Set(left), Set(right.map { ArtPixel(width - 1 - $0.x, $0.y, $0.ink) }))
    }

    func testDetailScalesTheArtSmoothly() {
        // The same pose at twice the detail covers the same area with 4× the pixels.
        let f = still(.happy)
        let coarse = SpriteRenderer.characterPixels(f, outline: false, detail: 3).count
        let fine = SpriteRenderer.characterPixels(f, outline: false, detail: 6).count
        XCTAssertEqual(Double(fine) / Double(coarse), 4, accuracy: 0.25)
        // Fine enough for real detail: the eyes have a shine.
        XCTAssertTrue(SpriteRenderer.characterPixels(f, outline: false).contains { $0.ink == .shine })
    }

    func testSceneLayersLineUp() {
        var f = still(.neutral)
        f.x = 10
        let d = 4
        let scene = SpriteRenderer.scene(f, groundTop: 5, outline: false, detail: d)
        let body = SpriteRenderer.characterPixels(f, outline: false, detail: d)
        let shifted = Set(body.map { ArtPixel($0.x + 10 * d, $0.y + 5 * d, $0.ink) })
        XCTAssertTrue(shifted.isSubset(of: Set(scene)))
        XCTAssertTrue(scene.contains { $0.ink == .shadow && $0.y >= 19 * d }, "shadow on the ground")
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
