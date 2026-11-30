import AsterCharacter

public struct ArtPixel: Hashable, Sendable {
    public var x: Int
    public var y: Int
    public var ink: Ink

    public init(_ x: Int, _ y: Int, _ ink: Ink) {
        self.x = x
        self.y = y
        self.ink = ink
    }
}

/// Turns a `CharacterFrame` into a list of colored art pixels.
///
/// The sprite lives in a 15×15 cell:
///
///     rows 0–2   the Claude-style starburst "tuft" (or a hat)
///     rows 3–11  the rounded coral body, face at rows 5–10
///     rows 12–13 two stubby legs
///     row  14    soft shadow
///
/// Pure function, no AppKit — rendered identically in the Touch Bar, the
/// floating window, the menu bar icon and the test suite.
public enum SpriteRenderer {
    public static let size = 15

    // MARK: Scene

    /// The character standing on the ground plus its particles, in stage
    /// coordinates. `groundTop` is the stage row where the sprite cell's top
    /// row sits when standing on the ground.
    public static func scene(_ f: CharacterFrame, groundTop: Int, outline: Bool) -> [ArtPixel] {
        var out: [ArtPixel] = []
        out.reserveCapacity(260)
        let groundRow = groundTop + 13 // last row of the legs

        if f.shadow && f.sink == 0 && !f.pancake {
            let shrink = min(2, f.lift / 2)
            for x in (4 + shrink)...(10 - shrink) {
                out.append(ArtPixel(f.x + x + f.tremble, groundTop + 14, .shadow))
            }
        }

        let dy = groundTop - f.lift + f.sink
        for p in characterPixels(f, outline: outline) {
            let y = p.y + dy
            if f.sink > 0 && y > groundRow { continue } // underground
            out.append(ArtPixel(p.x + f.x + f.tremble, y, p.ink))
        }

        for particle in f.particles {
            for (cx, cy) in particle.glyph.cells {
                out.append(ArtPixel(particle.x + cx, particle.y + cy, particle.ink))
            }
        }
        return out
    }

    // MARK: Character

    /// Character pixels in sprite-local coordinates (before lift/sink/x).
    public static func characterPixels(_ f: CharacterFrame, outline: Bool) -> [ArtPixel] {
        var c = Canvas()
        // Gaze is in screen space; pre-flip it so mirroring lands it right.
        let gx = clamp(f.mirrored ? -f.gazeX : f.gazeX, -1, 1)
        let gy = clamp(f.gazeY, -1, 1)

        if f.pancake {
            drawPancake(&c, f)
        } else {
            let d = clamp(f.bodyDrop, -1, 2)
            drawLegs(&c, f.legs, d: d)
            if f.outfit.hands != .coffee || f.arms != .down {
                drawArms(&c, f.arms, d: d)
            } else {
                drawArms(&c, .down, d: d, skipRight: true)
            }
            drawBody(&c, d: d)
            drawFace(&c, f, d: d, gx: gx, gy: gy)
            drawEyewear(&c, f.outfit.eyes, d: d)
            drawHead(&c, f, d: d)
            drawHands(&c, f, d: d)
            drawEffects(&c, f, d: d)
        }

        if f.mirrored { c.mirror() }
        if outline { c.addOutline() }
        return c.pixels
    }

    // MARK: Body parts

    private static func drawBody(_ c: inout Canvas, d: Int) {
        let rows: [(Int, ClosedRange<Int>)] = [
            (3, 4...10), (4, 3...11), (5, 2...12), (6, 2...12), (7, 2...12),
            (8, 2...12), (9, 2...12), (10, 2...12), (11, 3...11),
        ]
        for (y, xs) in rows {
            for x in xs { c[x, y + d] = .body }
        }
        for x in 3...11 { c[x, 11 + d] = .bodyShade }
        for y in 6...10 { c[12, y + d] = .bodyShade }
        c[4, 4 + d] = .bodyLight
        c[3, 5 + d] = .bodyLight
    }

    private static func drawLegs(_ c: inout Canvas, _ pose: LegPose, d: Int) {
        guard d < 2 else { return } // sitting: legs tucked under the body
        let left = [(4, 12), (5, 12), (4, 13), (5, 13)]
        let right = [(9, 12), (10, 12), (9, 13), (10, 13)]
        var cells: [(Int, Int)]
        switch pose {
        case .stand: cells = left + right
        case .walkA: cells = left + [(9, 12), (10, 12)]
        case .walkB: cells = right + [(4, 12), (5, 12)]
        case .tucked: cells = [(4, 12), (5, 12), (9, 12), (10, 12)]
        case .dangle: cells = [(4, 12), (4, 13), (3, 14), (10, 12), (10, 13), (11, 14)]
        case .hidden: cells = []
        }
        if d < 0 && pose != .hidden {
            cells += [(4, 11), (5, 11), (9, 11), (10, 11)]
        }
        for (x, y) in cells { c[x, y] = .bodyShade }
    }

    private static func drawArms(_ c: inout Canvas, _ pose: ArmPose, d: Int, skipRight: Bool = false) {
        var left: [(Int, Int)] = [(1, 8), (1, 9)]
        var right: [(Int, Int)] = [(13, 8), (13, 9)]
        switch pose {
        case .down, .facepalm, .typeA, .typeB: break
        case .up:
            left = [(1, 6), (0, 5)]
            right = [(13, 6), (14, 5)]
        case .out:
            left = [(1, 7), (0, 7)]
            right = [(13, 7), (14, 7)]
        case .waveA: right = [(13, 6), (14, 5)]
        case .waveB: right = [(13, 7), (14, 7)]
        }
        if pose == .typeA || pose == .typeB { return } // drawn over the laptop
        for (x, y) in left { c[x, y + d] = .bodyShade }
        if !skipRight {
            for (x, y) in right { c[x, y + d] = .bodyShade }
        }
    }

    private static func drawFace(_ c: inout Canvas, _ f: CharacterFrame, d: Int, gx: Int, gy: Int) {
        let y0 = 6 + d
        let y1 = 9 + d

        if f.blush {
            c[3, y1] = .blush
            c[11, y1] = .blush
        }

        // Eyes: defined for the left eye, mirrored for the right one.
        var leftEye: [(Int, Int, Ink)]
        var followsGaze = true
        switch f.eyes {
        case .open:
            leftEye = [(4, y0, .shine), (5, y0, .eye), (4, y0 + 1, .eye), (5, y0 + 1, .eye)]
        case .wide:
            leftEye = [(4, y0 - 1, .shine), (5, y0 - 1, .eye), (4, y0, .eye), (5, y0, .eye), (4, y0 + 1, .eye), (5, y0 + 1, .eye)]
        case .closed:
            leftEye = [(4, y0 + 1, .eye), (5, y0 + 1, .eye)]
        case .half:
            leftEye = [(4, y0, .bodyShade), (5, y0, .bodyShade), (4, y0 + 1, .eye), (5, y0 + 1, .eye)]
        case .happy:
            leftEye = [(3, y0 + 1, .eye), (4, y0, .eye), (5, y0 + 1, .eye)]
            followsGaze = false
        case .laugh:
            leftEye = [(4, y0 - 1, .eye), (5, y0, .eye), (4, y0 + 1, .eye)]
            followsGaze = false
        case .dizzy:
            leftEye = [(3, y0 - 1, .eye), (5, y0 - 1, .eye), (4, y0, .eye), (3, y0 + 1, .eye), (5, y0 + 1, .eye)]
            followsGaze = false
        case .heart:
            leftEye = [(3, y0 - 1, .heart), (5, y0 - 1, .heart), (3, y0, .heart), (4, y0, .heart), (5, y0, .heart), (4, y0 + 1, .heart)]
            followsGaze = false
        }
        let rightEye = leftEye.map { (14 - $0.0, $0.1, $0.2) }
        let ox = followsGaze ? gx : 0
        let oy = followsGaze ? gy : 0
        for (x, y, ink) in leftEye + rightEye { c[x + ox, y + oy] = ink }

        // Brows
        var brows: [(Int, Int)] = []
        switch f.brows {
        case .none: break
        case .angry: brows = [(4, y0 - 2), (5, y0 - 1)]
        case .worried: brows = [(4, y0 - 1), (5, y0 - 2)]
        case .flat: brows = [(4, y0 - 2), (5, y0 - 2)]
        case .raised: brows = [(4, y0 - 3), (5, y0 - 3)]
        case .quizzical:
            c[4, y0 - 1] = .eye; c[5, y0 - 1] = .eye
            c[9, y0 - 3] = .eye; c[10, y0 - 3] = .eye
        }
        for (x, y) in brows {
            c[x, y] = .eye
            c[14 - x, y] = .eye
        }

        // Mouth
        var mouth: [(Int, Int, Ink)] = []
        switch f.mouth {
        case .hidden: break
        case .smallSmile: mouth = [(6, y1, .mouth), (7, y1 + 1, .mouth), (8, y1, .mouth)]
        case .smile: mouth = [(5, y1, .mouth), (6, y1 + 1, .mouth), (7, y1 + 1, .mouth), (8, y1 + 1, .mouth), (9, y1, .mouth)]
        case .open:
            mouth = (5...9).map { ($0, y1, .mouth) } + [(6, y1 + 1, .mouth), (7, y1 + 1, .tongue), (8, y1 + 1, .mouth)]
        case .o: mouth = [(7, y1, .mouth), (7, y1 + 1, .mouth)]
        case .flat: mouth = [(6, y1 + 1, .mouth), (7, y1 + 1, .mouth), (8, y1 + 1, .mouth)]
        case .frown: mouth = [(6, y1, .mouth), (7, y1, .mouth), (8, y1, .mouth), (5, y1 + 1, .mouth), (9, y1 + 1, .mouth)]
        case .wavy: mouth = [(5, y1 + 1, .mouth), (6, y1, .mouth), (7, y1 + 1, .mouth), (8, y1, .mouth), (9, y1 + 1, .mouth)]
        case .smirk: mouth = [(6, y1 + 1, .mouth), (7, y1 + 1, .mouth), (8, y1 + 1, .mouth), (9, y1, .mouth)]
        case .yawn:
            mouth = [(7, y1 - 1, .mouth), (6, y1, .mouth), (7, y1, .mouth), (8, y1, .mouth),
                     (6, y1 + 1, .mouth), (7, y1 + 1, .tongue), (8, y1 + 1, .mouth)]
        case .cat: mouth = [(5, y1, .mouth), (6, y1 + 1, .mouth), (7, y1, .mouth), (8, y1 + 1, .mouth), (9, y1, .mouth)]
        }
        for (x, y, ink) in mouth { c[x, y] = ink }

        if f.arms == .facepalm {
            for (x, y) in [(9, 6), (10, 6), (9, 7), (10, 7)] { c[x, y + d] = .bodyLight }
            c[11, 8 + d] = .bodyShade
        }
    }

    private static func drawEyewear(_ c: inout Canvas, _ accessory: Accessory?, d: Int) {
        let y0 = 6 + d
        switch accessory {
        case .glasses:
            var rim: [(Int, Int)] = []
            for x in 3...6 { rim += [(x, y0 - 1), (x, y0 + 2)] }
            rim += [(3, y0), (6, y0), (3, y0 + 1), (6, y0 + 1)]
            for (x, y) in rim {
                c[x, y] = .rim
                c[14 - x, y] = .rim
            }
            c[7, y0] = .rim
        case .shades:
            for x in 3...6 {
                c[x, y0 - 1] = .frame; c[14 - x, y0 - 1] = .frame
                c[x, y0] = .lens; c[14 - x, y0] = .lens
                c[x, y0 + 1] = .lens; c[14 - x, y0 + 1] = .lens
            }
            c[7, y0 - 1] = .frame
            c[7, y0] = .frame
            c[4, y0] = .glint
            c[9, y0] = .glint
        default:
            break
        }
    }

    private static func drawHead(_ c: inout Canvas, _ f: CharacterFrame, d: Int) {
        var showStar = true
        switch f.outfit.head {
        case .headphones:
            let band = [(2, 4), (2, 3), (3, 2), (4, 2), (5, 2), (6, 2), (7, 2), (8, 2), (9, 2), (10, 2), (11, 2), (12, 3), (12, 4)]
            for (x, y) in band { c[x, y + d] = .phones }
            for y in 5...7 {
                for x in 1...2 {
                    c[x, y + d] = .phones
                    c[14 - x, y + d] = .phones
                }
            }
            c[1, 6 + d] = .phonesAccent
            c[13, 6 + d] = .phonesAccent
        case .partyHat:
            showStar = false
            c[7, -2 + d] = .hatPom
            c[7, -1 + d] = .hatA
            c[6, 0 + d] = .hatA; c[7, 0 + d] = .hatB; c[8, 0 + d] = .hatA
            c[6, 1 + d] = .hatB; c[7, 1 + d] = .hatA; c[8, 1 + d] = .hatB
            c[5, 2 + d] = .hatA; c[6, 2 + d] = .hatB; c[7, 2 + d] = .hatA; c[8, 2 + d] = .hatB; c[9, 2 + d] = .hatA
        case .nightcap:
            showStar = false
            for x in 4...10 { c[x, 2 + d] = .cap }
            for x in 5...11 { c[x, 1 + d] = .cap }
            for x in 7...12 { c[x, 0 + d] = .cap }
            c[13, 1 + d] = .cap
            c[13, 2 + d] = .capPom
        default:
            break
        }
        guard showStar else { return }
        let arms: [(Int, Int)]
        let ink: Ink = f.star == .dim ? .starDim : .star
        switch f.star {
        case .plus, .dim: arms = [(7, 0), (6, 1), (8, 1), (7, 2)]
        case .cross: arms = [(6, 0), (8, 0), (6, 2), (8, 2)]
        }
        for (x, y) in arms { c[x, y + d] = ink }
        c[7, 1 + d] = f.star == .dim ? .starDim : .starCore
    }

    private static func drawHands(_ c: inout Canvas, _ f: CharacterFrame, d: Int) {
        switch f.outfit.hands {
        case .coffee:
            for y in 8...10 {
                c[13, y + d] = .cup
                c[14, y + d] = .cup
            }
            c[13, 7 + d] = .coffee
            c[14, 7 + d] = .coffee
            c[15, 8 + d] = .cup
            c[15, 9 + d] = .cup
        case .laptop:
            for y in 9...11 {
                for x in 4...10 { c[x, y] = .laptop }
            }
            c[7, 10] = .screenGlow
            for x in 3...11 { c[x, 12] = .laptopDark }
            switch f.arms {
            case .typeA: c[3, 11] = .bodyShade; c[11, 10] = .bodyShade
            case .typeB: c[3, 10] = .bodyShade; c[11, 11] = .bodyShade
            default: break
            }
        default:
            break
        }
    }

    private static func drawEffects(_ c: inout Canvas, _ f: CharacterFrame, d: Int) {
        if f.sweat {
            c[12, 3 + d] = .sweat
            c[12, 4 + d] = .sweat
            c[13, 4 + d] = .sweat
        }
        if f.anger {
            for (x, y) in [(11, 0), (13, 0), (12, 1), (11, 2), (13, 2)] { c[x, y + d] = .anger }
        }
        if f.thinkingDots > 0 {
            for (i, x) in [11, 13, 15].enumerated() where i < f.thinkingDots {
                c[x, 1 + d] = .shine
            }
        }
        if let phase = f.dizzyPhase {
            let ring = [(1, 2), (4, 0), (8, -1), (12, 0), (14, 2), (7, -2)]
            for k in [phase, phase + 3] {
                let (x, y) = ring[((k % ring.count) + ring.count) % ring.count]
                c[x, y + d] = .sparkle
            }
        }
    }

    private static func drawPancake(_ c: inout Canvas, _ f: CharacterFrame) {
        let rows: [(Int, ClosedRange<Int>)] = [(10, 3...11), (11, 1...13), (12, 1...13), (13, 2...12)]
        for (y, xs) in rows {
            for x in xs { c[x, y] = .body }
        }
        for x in 2...12 { c[x, 13] = .bodyShade }
        for (x, y) in [(3, 10), (5, 10), (4, 11), (3, 12), (5, 12)] {
            c[x, y] = .eye
            c[14 - x, y] = .eye
        }
        for (x, y) in [(7, 7), (6, 8), (8, 8), (7, 9)] { c[x, y] = .starDim }
        if let phase = f.dizzyPhase {
            let ring = [(2, 8), (5, 6), (9, 6), (12, 8)]
            c[ring[phase % 4].0, ring[phase % 4].1] = .sparkle
        }
    }

    // MARK: Helpers

    private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(hi, max(lo, v)) }
}

/// A sparse pixel canvas that remembers paint order (later paint wins).
private struct Canvas {
    private var index: [Int: Int] = [:]
    private(set) var pixels: [ArtPixel] = []

    private static func key(_ x: Int, _ y: Int) -> Int { (x + 64) * 256 + (y + 64) }

    subscript(x: Int, y: Int) -> Ink? {
        get { index[Self.key(x, y)].map { pixels[$0].ink } }
        set {
            guard let ink = newValue else { return }
            let k = Self.key(x, y)
            if let i = index[k] {
                pixels[i].ink = ink
            } else {
                index[k] = pixels.count
                pixels.append(ArtPixel(x, y, ink))
            }
        }
    }

    mutating func mirror() {
        let old = pixels
        pixels = []
        index = [:]
        for p in old { self[SpriteRenderer.size - 1 - p.x, p.y] = p.ink }
    }

    /// A 1px dark outline around the silhouette so Aster stays readable on
    /// any wallpaper. Outline pixels are drawn first (underneath).
    mutating func addOutline() {
        var ring: [ArtPixel] = []
        var seen = Set<Int>()
        for p in pixels {
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = p.x + dx, ny = p.y + dy
                let k = Self.key(nx, ny)
                if index[k] == nil && !seen.contains(k) {
                    seen.insert(k)
                    ring.append(ArtPixel(nx, ny, .outline))
                }
            }
        }
        let body = pixels
        pixels = []
        index = [:]
        for p in ring + body { self[p.x, p.y] = p.ink }
    }
}
