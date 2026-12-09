import AsterCharacter
import Foundation

/// The space Aster moves in, measured in art pixels.
public struct Stage: Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = max(SpriteRenderer.size, width)
        self.height = max(SpriteRenderer.size, height)
    }

    /// Stage row of the sprite cell's top edge when standing on the ground.
    public var groundTop: Int { height - SpriteRenderer.size }
    public var maxX: Double { Double(width - SpriteRenderer.size) }
    public var canWalk: Bool { width >= SpriteRenderer.size + 10 }
}

/// Things that happen inside an animation that the brain may care about.
public enum AnimatorEvent: Equatable, Sendable {
    case bugCaught, bugEscaped, landed
}

/// The puppet: turns directives into continuous motion. Call `update(dt:)`
/// on a timer and draw `frame()`. Deterministic given a seed.
public final class Animator {
    public private(set) var stage: Stage
    public private(set) var time: Double = 0
    public private(set) var mood: Face = .happy
    public private(set) var outfit = Outfit()
    public private(set) var isAsleep = false
    public private(set) var speech: Speech?
    public private(set) var speechStarted: Double = 0
    public private(set) var x: Double

    /// Where Aster should look (screen space, -1...1). Set by the app when
    /// "watch the cursor" is on; nil = look around on its own.
    public var gazeTarget: (dx: Int, dy: Int)?
    public var onEvent: ((AnimatorEvent) -> Void)?

    private var flashFace: Face?
    private var flashUntil: Double = 0
    private var facingLeft = false
    private var action: ActiveAction?
    private var walkTarget: Double?
    private let walkSpeed = 9.0
    private var particles: [Particle] = []
    private var heldLift: Double?
    private var heldSince: Double = 0
    private var airLift: Double = 0
    private var fallVelocity: Double = 0
    private var nextBlink: Double = 1.5
    private var blinkUntil: Double = -1
    private var idleGaze = (0, 0)
    private var idleGazeUntil: Double = 0
    private var nextIdleGaze: Double = 2
    private var nextTwinkle: Double = 4
    private var twinkleUntil: Double = -1
    private var nextAmbient: Double = 0
    private var bug: (x: Double, vx: Double)?
    /// Bobbing along to music.
    public private(set) var isGrooving = false
    private var rng: SeededRandom

    private struct ActiveAction {
        let kind: CharacterAction
        let start: Double
        var duration: Double
        var fired: Set<Int> = []
    }

    private struct Particle {
        var kind: ParticleKind
        var x: Double, y: Double
        var vx: Double, vy: Double
        var gravity: Double = 0
        var age: Double = 0
        var life: Double
        var ink: Ink
        var glyph: Glyph
    }

    public init(stage: Stage, seed: UInt64 = 42) {
        self.stage = stage
        self.rng = SeededRandom(seed: seed)
        self.x = (stage.maxX / 2).rounded()
    }

    // MARK: Public state

    public var expression: Face {
        if isAsleep { return .sleeping }
        if let flashFace { return flashFace }
        if action?.kind == .celebrate { return .celebrating }
        return mood
    }

    public var currentAction: CharacterAction? { action?.kind }
    public var isHeld: Bool { heldLift != nil }
    public var isWalking: Bool { walkTarget != nil || action?.kind == .chaseBug }

    /// True while something is moving — views can tick faster.
    public var isBusy: Bool {
        isWalking || action != nil || !particles.isEmpty || isHeld || airLift > 0 || bug != nil || (isGrooving && !isAsleep)
    }

    public func setStage(_ newStage: Stage) {
        stage = newStage
        x = min(max(0, x), stage.maxX)
        if let t = walkTarget { walkTarget = min(max(0, t), stage.maxX) }
    }

    // MARK: Directives

    public func apply(_ directive: Directive) {
        switch directive {
        case .mood(let e):
            if e == .sleeping { fallAsleep() } else { mood = e }
        case .flash(let e, let seconds):
            if e == .sleeping { fallAsleep(); return }
            flashFace = e
            flashUntil = time + seconds
            switch e {
            case .surprised: burst(.exclamation)
            case .confused: burst(.question)
            case .love: burst(.sparkles, count: 3)
            case .annoyed: burst(.anger)
            case .celebrating: start(.celebrate)
            case .laughing: start(.hop)
            default: break
            }
        case .say(let s):
            speech = s
            speechStarted = time
        case .stopSpeaking:
            speech = nil
        case .perform(let a):
            start(a)
        case .wear(let a):
            outfit.wear(a)
        case .remove(let slot):
            outfit[slot] = nil
        case .undress:
            outfit = Outfit()
        case .sleep:
            fallAsleep()
        case .wake:
            isAsleep = false
        case .burst(let kind):
            burst(kind)
        case .walk(let fraction):
            guard stage.canWalk, !isAsleep else { return }
            walkTarget = (min(1, max(0, fraction)) * stage.maxX).rounded()
        case .groove(let on):
            isGrooving = on
        }
    }

    public func apply(_ directives: [Directive]) {
        directives.forEach(apply)
    }

    private func fallAsleep() {
        isAsleep = true
        action = nil
        walkTarget = nil
        bug = nil
        flashFace = nil
    }

    private func start(_ kind: CharacterAction) {
        guard !isAsleep, !isHeld else { return }
        var kind = kind
        if !stage.canWalk && (kind == .wander || kind == .chaseBug) { kind = .lookAround }

        switch kind {
        case .wander:
            var target = rng.unit() * stage.maxX
            if abs(target - x) < 12 { target = x < stage.maxX / 2 ? min(stage.maxX, x + 25) : max(0, x - 25) }
            walkTarget = target.rounded()
            action = ActiveAction(kind: .wander, start: time, duration: abs(target - x) / walkSpeed + 0.5)
            return
        case .chaseBug:
            let fromRight = x < stage.maxX / 2
            bug = (fromRight ? Double(stage.width - 5) : 1, fromRight ? -5 : 5)
            walkTarget = nil
        default:
            walkTarget = nil
        }
        action = ActiveAction(kind: kind, start: time, duration: Self.duration(of: kind))
    }

    static func duration(of kind: CharacterAction) -> Double {
        switch kind {
        case .lookAround: 2.6
        case .hop: 0.7
        case .wander: 3
        case .stretch: 2.2
        case .yawn: 2.0
        case .dance: 3.6
        case .spin: 1.3
        case .sneeze: 1.8
        case .peekaboo: 3.4
        case .chaseBug: 10
        case .wave: 1.6
        case .facepalm: 1.8
        case .faint: 2.8
        case .shiver: 1.2
        case .nod: 1.0
        case .headShake: 1.1
        case .celebrate: 2.6
        case .twinkle: 1.0
        case .levitate: 3.4
        case .phone: 4.5
        case .sideEye: 2.4
        }
    }

    // MARK: Touch / drag

    /// Is the stage point (in art px) on Aster? Generous for fingers.
    public func hitTest(stageX: Double, stageY: Double) -> Bool {
        let top = Double(stage.groundTop) - currentLift() - 2
        return stageX >= x - 2 && stageX <= x + Double(SpriteRenderer.size) + 2
            && stageY >= top && stageY <= Double(stage.height)
    }

    public func grab(atStageX stageX: Double) {
        if isAsleep { isAsleep = false }
        heldLift = min(4, Double(stage.groundTop))
        heldSince = time
        action = nil
        walkTarget = nil
        bug = nil
        drag(toStageX: stageX)
    }

    public func drag(toStageX stageX: Double) {
        guard isHeld else { return }
        let nx = min(max(0, stageX - Double(SpriteRenderer.size) / 2), stage.maxX)
        if abs(nx - x) > 0.5 { facingLeft = nx < x }
        x = nx.rounded()
    }

    /// Drops Aster. Returns how long it was held.
    @discardableResult
    public func release() -> Double {
        guard let lift = heldLift else { return 0 }
        heldLift = nil
        airLift = lift
        fallVelocity = 0
        return time - heldSince
    }

    // MARK: Simulation

    public func update(dt rawDt: Double) {
        let dt = min(max(0, rawDt), 0.25)
        time += dt

        if flashFace != nil && time >= flashUntil { flashFace = nil }
        if let s = speech, time - speechStarted >= s.duration { speech = nil }

        if time >= nextBlink {
            blinkUntil = time + 0.13
            nextBlink = time + (rng.chance(0.18) ? 0.32 : 2.2 + rng.unit() * 4.5)
        }
        if time >= nextIdleGaze {
            let dx = rng.weighted([(-1, 1.0), (0, 1.4), (1, 1.0)]) ?? 0
            let dy = rng.weighted([(-1, 0.7), (0, 2.0)]) ?? 0
            idleGaze = (dx, dy)
            idleGazeUntil = time + 0.9 + rng.unit() * 2
            nextIdleGaze = time + 3 + rng.unit() * 6
        }
        if time >= nextTwinkle {
            twinkleUntil = time + 0.3
            nextTwinkle = time + 5 + rng.unit() * 9
        }

        // Falling after being dropped.
        if heldLift == nil && airLift > 0 {
            fallVelocity += 70 * dt
            airLift -= fallVelocity * dt
            if airLift <= 0 {
                airLift = 0
                burst(.dust)
                onEvent?(.landed)
            }
        }

        // Walking.
        if let target = walkTarget, !isHeld {
            let step = walkSpeed * dt
            if abs(target - x) <= step {
                x = target
                walkTarget = nil
                if action?.kind == .wander { action = nil }
            } else {
                facingLeft = target < x
                x += target > x ? step : -step
            }
        }

        updateAction(dt)
        updateParticles(dt)
        emitAmbient()
    }

    private func updateAction(_ dt: Double) {
        guard var a = action else { return }
        let e = time - a.start

        func once(_ id: Int, at t: Double, _ body: () -> Void) {
            if e >= t && !a.fired.contains(id) {
                a.fired.insert(id)
                body()
            }
        }

        switch a.kind {
        case .hop: once(0, at: 0.65) { burst(.dust) }
        case .sneeze: once(0, at: 0.95) { burst(.sparkles) }
        case .peekaboo: once(0, at: 2.4) { burst(.exclamation) }
        case .celebrate:
            once(0, at: 0.75) { burst(.sparkles, count: 4) }
        case .twinkle: once(0, at: 0) { burst(.sparkles) }
        case .levitate:
            once(0, at: 0.2) { burst(.sparkles) }
            once(1, at: 3.2) { burst(.dust) }
        case .dance: once(0, at: 0) { burst(.notes) }
        case .faint: once(0, at: 0.4) { burst(.dust) }
        case .chaseBug:
            if var b = bug {
                if rng.chance(dt * 0.6) { b.vx = -b.vx }
                b.x += b.vx * dt
                if b.x < 1 || b.x > Double(stage.width - 5) {
                    b.vx = -b.vx
                    b.x = min(max(1, b.x), Double(stage.width - 5))
                }
                let center = x + 7
                let chase = 11.5 * dt
                if abs(b.x + 2 - center) > 2 {
                    facingLeft = b.x + 2 < center
                    x = min(max(0, x + (facingLeft ? -chase : chase)), stage.maxX)
                }
                bug = b
                if abs(b.x + 2 - (x + 7)) < 3.5 {
                    bug = nil
                    burst(.sparkles)
                    flashFace = .happy
                    flashUntil = time + 1.6
                    action = nil
                    onEvent?(.bugCaught)
                    return
                }
            }
        default: break
        }

        if e >= a.duration {
            if a.kind == .chaseBug, bug != nil {
                bug = nil
                flashFace = .disappointed
                flashUntil = time + 2
                onEvent?(.bugEscaped)
            }
            if a.kind == .wander { walkTarget = nil }
            action = nil
        } else {
            action = a
        }
    }

    private func updateParticles(_ dt: Double) {
        guard !particles.isEmpty else { return }
        for i in particles.indices {
            particles[i].vy += particles[i].gravity * dt
            particles[i].x += particles[i].vx * dt
            particles[i].y += particles[i].vy * dt
            particles[i].age += dt
            if particles[i].kind == .zzz && particles[i].age > 1.1 { particles[i].glyph = .zBig }
            if particles[i].kind == .sparkles {
                particles[i].glyph = Int(particles[i].age / 0.15) % 2 == 0 ? .sparklePlus : .sparkleCross
            }
        }
        let w = Double(stage.width), h = Double(stage.height)
        particles.removeAll { p in
            p.age >= p.life || p.x < -6 || p.x > w + 6 || p.y < -8 || p.y > h + 2
        }
    }

    private func emitAmbient() {
        guard time >= nextAmbient else { return }
        nextAmbient = time + 0.3
        let phase = time
        if isAsleep {
            if Int(phase / 0.3) % 6 == 0 { burst(.zzz) }
            return
        }
        switch expression {
        case .celebrating where Int(phase / 0.3) % 6 == 0: burst(.sparkles, count: 2)
        case .nervous where Int(phase / 0.3) % 8 == 0: burst(.sweat)
        case .confused where Int(phase / 0.3) % 10 == 0: burst(.question)
        default: break
        }
        if outfit.hands == .coffee && Int(phase / 0.3) % 4 == 0 { burst(.steam) }
        if action?.kind == .dance && outfit.head == .headphones { burst(.notes, count: 1) }
        if isGrooving && action == nil && Int(phase / 0.3) % 8 == 0 { burst(.notes, count: 1) }
    }

    // MARK: Particles

    private func currentLift() -> Double {
        if let held = heldLift { return held }
        if airLift > 0 { return airLift }
        guard let a = action else { return 0 }
        let p = (time - a.start) / a.duration
        switch a.kind {
        case .hop: return (sin(p * .pi) * 4).rounded()
        case .celebrate: return 0 // no childish jumping
        case .levitate:
            if p < 0.15 { return (p / 0.15 * 4).rounded() }
            if p > 0.85 { return ((1 - p) / 0.15 * 4).rounded() }
            return (4 + sin((time - a.start) * 5)).rounded()
        default: return 0
        }
    }

    /// Converts a sprite-local point into stage coordinates (respects facing).
    private func anchor(_ dx: Double, _ dy: Double) -> (Double, Double) {
        let lx = facingLeft ? Double(SpriteRenderer.size - 1) - dx : dx
        return (x + lx, Double(stage.groundTop) - currentLift() + dy)
    }

    private func spread(_ amount: Double) -> Double { (rng.unit() * 2 - 1) * amount }

    public func burst(_ kind: ParticleKind, count: Int? = nil) {
        switch kind {
        case .confetti:
            let inks: [Ink] = [.confettiA, .confettiB, .confettiC, .confettiD]
            let (ax, ay) = anchor(7, 2)
            for _ in 0..<(count ?? 16) {
                particles.append(Particle(kind: kind, x: ax + spread(4), y: ay, vx: spread(14), vy: -10 - rng.unit() * 14,
                                          gravity: 28, life: 1.6, ink: rng.pick(inks) ?? .confettiA,
                                          glyph: rng.chance(0.4) ? .dash : .dot))
            }
        case .hearts:
            let (ax, ay) = anchor(9, -1)
            for _ in 0..<(count ?? 3) {
                particles.append(Particle(kind: kind, x: ax + spread(4), y: ay, vx: spread(2), vy: -5 - rng.unit() * 2,
                                          life: 1.8, ink: .heart, glyph: .heartSmall))
            }
        case .sparkles:
            let (ax, ay) = anchor(7, 3)
            for _ in 0..<(count ?? 5) {
                particles.append(Particle(kind: kind, x: ax + spread(9), y: ay + spread(4), vx: spread(3), vy: -2,
                                          life: 0.7, ink: .sparkle, glyph: .sparklePlus))
            }
        case .zzz:
            let (ax, ay) = anchor(12, 1)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: 1.8, vy: -2.6, life: 2.6, ink: .zzz, glyph: .zSmall))
        case .notes:
            let (ax, ay) = anchor(rng.chance(0.5) ? 1 : 12, 0)
            for _ in 0..<(count ?? 2) {
                particles.append(Particle(kind: kind, x: ax + spread(2), y: ay, vx: spread(3), vy: -5,
                                          life: 1.5, ink: .note, glyph: .note))
            }
        case .question:
            let (ax, ay) = anchor(12, -4)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: 0, vy: -0.8, life: 1.5, ink: .question, glyph: .question))
        case .exclamation:
            let (ax, ay) = anchor(13, -5)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: 0, vy: -0.5, life: 1.1, ink: .anger, glyph: .exclamation))
        case .sweat:
            let (ax, ay) = anchor(13, 5)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: 0.5, vy: 2, gravity: 18, life: 0.8, ink: .sweat, glyph: .dot))
        case .anger:
            let (ax, ay) = anchor(12, -1)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: 0, vy: -1, life: 1.0, ink: .anger, glyph: .angerMark))
        case .dust:
            let (ax, ay) = anchor(7, 13)
            for i in 0..<4 {
                let dir: Double = i % 2 == 0 ? -1 : 1
                particles.append(Particle(kind: kind, x: ax + dir * 4, y: ay, vx: dir * (5 + rng.unit() * 3), vy: -1.5,
                                          life: 0.45, ink: .dust, glyph: .dot))
            }
        case .steam:
            let (ax, ay) = anchor(13.5, 5)
            particles.append(Particle(kind: kind, x: ax, y: ay, vx: spread(0.8), vy: -3, life: 1.0, ink: .steam, glyph: .dot))
        }
        if particles.count > 90 { particles.removeFirst(particles.count - 90) }
    }

    // MARK: Frame

    public func frame() -> CharacterFrame {
        var f = CharacterFrame()
        f.x = Int(x.rounded())
        f.mirrored = facingLeft
        f.outfit = outfit
        var gazeOverride: (Int, Int)?

        // 1. Face from the expression.
        let expr = expression
        switch expr {
        case .neutral:
            f.mouth = .smallSmile
        case .happy:
            f.mouth = .smile
        case .sleeping:
            f.eyes = .closed
            f.mouth = Int(time / 1.8) % 2 == 0 ? .hidden : .o
            f.star = .dim
            f.bodyDrop = 2
        case .confused:
            f.mouth = .wavy; f.brows = .quizzical
            gazeOverride = (Int(time / 1.2) % 2 == 0 ? -1 : 1, 0)
        case .surprised:
            f.eyes = .wide; f.mouth = .o; f.brows = .raised
        case .thinking:
            f.mouth = .smirk; f.brows = .quizzical
            gazeOverride = (1, -1)
            f.thinkingDots = 1 + Int(time * 2) % 3
        case .laughing:
            f.eyes = .laugh; f.mouth = .open
            f.bodyDrop = Int(time * 5) % 2
        case .annoyed:
            f.eyes = .half; f.mouth = .flat; f.brows = .angry; f.anger = true
        case .celebrating:
            f.eyes = .happy; f.mouth = .smirk; f.arms = .point
            f.outfit.eyes = .shades
        case .working:
            f.mouth = .flat
            gazeOverride = (0, 1)
            if f.outfit.hands == nil { f.outfit.hands = .laptop }
            if f.outfit.hands == .laptop { f.arms = Int(time * 5) % 2 == 0 ? .typeA : .typeB }
        case .bored:
            f.eyes = .half; f.mouth = .flat; f.star = .dim
            gazeOverride = (Int(time / 4) % 2 == 0 ? -1 : 1, 0)
        case .nervous:
            f.mouth = .wavy; f.brows = .worried; f.sweat = true
            if time.truncatingRemainder(dividingBy: 2.2) < 0.3 { f.tremble = Int(time * 20) % 2 == 0 ? 1 : -1 }
        case .serious:
            f.eyes = .half; f.mouth = .flat; f.brows = .flat
        case .disappointed:
            f.eyes = .half; f.mouth = .frown; f.brows = .worried; f.star = .dim
            gazeOverride = (0, 1)
        case .dizzy:
            f.eyes = .dizzy; f.mouth = .wavy
            f.dizzyPhase = Int(time * 6) % 6
        case .love: // "stoked"
            f.eyes = .heart; f.mouth = .smirk
        case .sleepy:
            // Nodding off: heavy lids, head dipping now and then.
            f.eyes = Int(time / 2.4) % 3 == 2 ? .closed : .sleepy
            f.mouth = .hidden; f.star = .dim
            if time.truncatingRemainder(dividingBy: 3.2) < 0.9 { f.bodyDrop = 1 }
        }

        // 2. Idle breathing (a 1px squash every few seconds).
        if !isAsleep && f.bodyDrop == 0 && time.truncatingRemainder(dividingBy: 2.8) < 0.35 {
            f.bodyDrop = 1
        }

        // Grooving to music: a little head-bob on the beat.
        if isGrooving && !isAsleep && action == nil && !isWalking && f.bodyDrop <= 1 {
            f.bodyDrop = Int(time / 0.32) % 2 == 0 ? 1 : 0
            if f.mouth == .smallSmile { f.mouth = .smile }
        }

        // 3. Body actions.
        if let a = action { applyAction(a, to: &f, gaze: &gazeOverride) }

        // 4. Walking legs.
        if isWalking && !isHeld {
            f.legs = Int(time * 7) % 2 == 0 ? .walkA : .walkB
            if f.bodyDrop == 1 { f.bodyDrop = 0 }
        }

        // 5. Held / falling.
        if isHeld {
            let held = time - heldSince
            f.legs = .dangle
            f.arms = .up
            f.bodyDrop = 0
            f.lift = Int(heldLift ?? 3)
            if held < 2.5 {
                f.eyes = .wide; f.mouth = .o; f.brows = .raised
            } else {
                f.eyes = .half; f.mouth = .flat; f.brows = .angry
            }
            gazeOverride = (0, 1)
        } else if airLift > 0 {
            f.lift = Int(airLift.rounded())
            f.legs = .dangle
            f.arms = .up
        } else if f.lift == 0 {
            f.lift = Int(currentLift())
        }
        if f.lift >= 2 && f.legs == .stand { f.legs = .tucked }

        // 6. Can't carry a laptop while moving around.
        if f.outfit.hands == .laptop && (isWalking || isHeld || f.lift > 0 || isAsleep || f.arms == .up) {
            f.outfit.hands = nil
            if f.arms == .typeA || f.arms == .typeB { f.arms = .down }
        }
        if isAsleep && f.outfit.hands == .coffee { f.outfit.hands = nil }

        // 7. Blink & twinkle.
        if time < blinkUntil && [.open, .wide, .half].contains(f.eyes) { f.eyes = .closed }
        if time < twinkleUntil && f.star == .plus { f.star = .cross }

        // 8. Gaze.
        if let (gx, gy) = gazeOverride {
            f.gazeX = gx; f.gazeY = gy
        } else if let target = gazeTarget {
            f.gazeX = target.dx; f.gazeY = target.dy
        } else if time < idleGazeUntil {
            f.gazeX = idleGaze.0; f.gazeY = idleGaze.1
        }

        // 9. Particles.
        var sprites: [ParticleSprite] = particles.map {
            ParticleSprite(x: Int($0.x.rounded()), y: Int($0.y.rounded()), glyph: $0.glyph, ink: $0.ink)
        }
        if let b = bug {
            sprites.append(ParticleSprite(x: Int(b.x.rounded()), y: stage.groundTop + 11,
                                          glyph: Int(time * 8) % 2 == 0 ? .bugA : .bugB, ink: .bug))
        }
        f.particles = sprites
        return f
    }

    private func applyAction(_ a: ActiveAction, to f: inout CharacterFrame, gaze: inout (Int, Int)?) {
        let e = time - a.start
        let p = min(1, e / a.duration)
        switch a.kind {
        case .lookAround:
            let steps: [(Double, (Int, Int))] = [(0.6, (-1, 0)), (1.2, (1, 0)), (1.7, (0, -1)), (2.2, (1, -1))]
            gaze = steps.first(where: { e < $0.0 })?.1 ?? (0, 0)
        case .hop:
            f.lift = Int((sin(p * .pi) * 4).rounded())
        case .wander:
            break
        case .stretch:
            if p > 0.15 && p < 0.85 {
                f.bodyDrop = -1; f.arms = .up; f.eyes = .closed; f.mouth = .o; f.star = .cross
            }
        case .yawn:
            if p > 0.1 && p < 0.85 { f.mouth = .yawn; f.eyes = .closed }
            if p > 0.2 && p < 0.7 { f.arms = .up }
        case .dance:
            f.mirrored = Int(e / 0.6) % 2 == 1
            f.bodyDrop = Int(e / 0.3) % 2
            f.arms = [.down, .waveA, .down, .point][Int(e / 0.3) % 4]
            f.eyes = .happy; f.mouth = .smirk
        case .spin:
            f.mirrored = Int(e / 0.12) % 2 == 0
            if p > 0.65 { f.eyes = .dizzy; f.dizzyPhase = Int(time * 6) % 6; f.mouth = .wavy }
        case .sneeze:
            if p < 0.52 {
                f.eyes = .half; f.mouth = .o; f.brows = .raised
            } else if p < 0.72 {
                f.eyes = .closed; f.mouth = .open; f.tremble = -1; f.lift = 1
            } else {
                f.mouth = .smallSmile
            }
        case .peekaboo:
            if p < 0.25 {
                f.sink = Int(p / 0.25 * 16)
            } else if p < 0.6 {
                f.sink = 16
            } else if p < 0.7 {
                f.sink = Int((0.7 - p) / 0.1 * 16)
            } else {
                f.eyes = .wide; f.mouth = .open; f.arms = .up; f.brows = .raised
            }
            f.shadow = p >= 0.7
        case .chaseBug:
            f.eyes = .wide; f.mouth = .open
            if let b = bug { gaze = (b.x + 2 < x + 7 ? -1 : 1, 1) }
        case .wave:
            // A lazy two-finger salute.
            f.arms = e < 0.5 ? .waveB : .waveA
            f.mouth = .smile
        case .facepalm:
            f.arms = .facepalm; f.eyes = .closed; f.mouth = .frown; f.brows = .worried
        case .faint:
            if p < 0.18 {
                f.eyes = .dizzy; f.mouth = .wavy; f.dizzyPhase = Int(time * 6) % 6
            } else if p < 0.82 {
                f.pancake = true; f.dizzyPhase = Int(time * 4) % 4
            } else {
                f.lift = Int((sin((p - 0.82) / 0.18 * .pi) * 2).rounded())
            }
        case .shiver:
            f.tremble = Int(e / 0.06) % 2 == 0 ? 1 : -1
            f.mouth = .wavy; f.brows = .worried
        case .nod:
            f.bodyDrop = Int(e / 0.25) % 2
        case .headShake:
            gaze = (Int(e / 0.18) % 2 == 0 ? -1 : 1, 0)
            f.mouth = .flat; f.brows = .flat
        case .celebrate:
            // Shades slide down, a slow nod, then finger guns.
            f.outfit.eyes = .shades
            if p < 0.3 {
                f.eyewearDrop = Int(((0.3 - p) / 0.3 * 4).rounded())
                f.mouth = .smallSmile
            } else {
                f.eyes = .happy; f.mouth = .smirk
                f.arms = .point
                if p < 0.45 { f.bodyDrop = 1 }
            }
        case .twinkle:
            f.star = Int(e / 0.15) % 2 == 0 ? .cross : .plus
        case .levitate:
            f.legs = .dangle; f.arms = .out
            f.eyes = .happy; f.mouth = .smirk
            f.star = Int(e / 0.2) % 2 == 0 ? .cross : .plus
            f.shadow = true
        case .phone:
            // Scrolling his phone, minding his business. Smirks at a meme.
            f.arms = .phone
            gaze = (0, 1)
            f.mouth = (p > 0.45 && p < 0.65) ? .smirk : .flat
            if p > 0.45 && p < 0.65 { f.eyes = .happy }
        case .sideEye:
            // Judging your code.
            f.eyes = .side; f.brows = .flat; f.mouth = .flat
            if p > 0.55 { f.mouth = .smirk }
        }
    }
}
