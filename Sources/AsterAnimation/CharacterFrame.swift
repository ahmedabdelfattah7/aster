import AsterCharacter

public enum EyeStyle: Equatable, Sendable { case open, closed, happy, laugh, wide, half, dizzy, heart, sleepy, side }
public enum MouthStyle: Equatable, Sendable { case smallSmile, smile, open, o, flat, frown, wavy, smirk, yawn, cat, hidden }
public enum BrowStyle: Equatable, Sendable { case none, angry, worried, flat, raised, quizzical }
public enum ArmPose: Equatable, Sendable { case down, up, out, waveA, waveB, facepalm, typeA, typeB, point, phone }
public enum LegPose: Equatable, Sendable { case stand, walkA, walkB, tucked, dangle, hidden }
public enum StarStyle: Equatable, Sendable { case plus, cross, dim }

/// A particle as the renderer sees it: a glyph at a stage position.
public struct ParticleSprite: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var glyph: Glyph
    public var ink: Ink

    public init(x: Int, y: Int, glyph: Glyph, ink: Ink) {
        self.x = x
        self.y = y
        self.glyph = glyph
        self.ink = ink
    }
}

/// Everything needed to draw one frame of Aster. Pure data — produced by the
/// `Animator`, consumed by `SpriteRenderer`. Equatable so views can skip
/// redraws when nothing changed.
public struct CharacterFrame: Equatable, Sendable {
    /// Left edge of the 15×15 sprite cell, in art pixels, stage coordinates.
    public var x: Int = 0
    /// Pixels above the ground (jumping, being held).
    public var lift: Int = 0
    /// Pixels below the ground (peekaboo). Anything below ground is clipped.
    public var sink: Int = 0
    /// Body offset: -1 = stretched tall, 0 = normal, 1 = breathing squash, 2 = sitting.
    public var bodyDrop: Int = 0
    /// Flattened like a pancake (fainting).
    public var pancake: Bool = false
    /// Facing left — the whole sprite is mirrored.
    public var mirrored: Bool = false
    /// Horizontal jitter in pixels (laughing, shivering).
    public var tremble: Int = 0

    public var eyes: EyeStyle = .open
    public var gazeX: Int = 0
    public var gazeY: Int = 0
    public var mouth: MouthStyle = .smallSmile
    public var brows: BrowStyle = .none
    public var blush: Bool = false
    public var arms: ArmPose = .down
    public var legs: LegPose = .stand
    public var star: StarStyle = .plus
    public var outfit: Outfit = Outfit()
    /// Shades sliding down onto the face (rows above their final spot).
    public var eyewearDrop: Int = 0

    public var sweat: Bool = false
    public var anger: Bool = false
    /// 0 = none, 1...3 = number of "thinking" dots.
    public var thinkingDots: Int = 0
    /// nil = no dizzy stars, otherwise the orbit phase.
    public var dizzyPhase: Int? = nil
    public var shadow: Bool = true

    /// Particles in stage coordinates.
    public var particles: [ParticleSprite] = []

    public init() {}
}
