import AsterCharacter
import Foundation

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

/// A dense grid of inks — what the renderer paints into. Coordinates are in
/// fine pixels: one art unit is `detail` fine pixels wide.
public struct Raster: Sendable {
    /// Fine-pixel coordinate of the grid's top-left cell.
    public let minX: Int
    public let minY: Int
    public let width: Int
    public let height: Int
    /// Row-major; 0 = empty, otherwise `ink.rawValue + 1`.
    public internal(set) var cells: [UInt8]

    public init(minX: Int, minY: Int, width: Int, height: Int) {
        self.minX = minX
        self.minY = minY
        self.width = max(0, width)
        self.height = max(0, height)
        cells = Array(repeating: 0, count: self.width * self.height)
    }

    public subscript(x: Int, y: Int) -> Ink? {
        let cx = x - minX, cy = y - minY
        guard cx >= 0, cy >= 0, cx < width, cy < height else { return nil }
        let v = cells[cy * width + cx]
        return v == 0 ? nil : Ink(rawValue: v - 1)
    }

    /// Every painted cell, row by row.
    public var pixels: [ArtPixel] {
        var out: [ArtPixel] = []
        for cy in 0..<height {
            for cx in 0..<width {
                let v = cells[cy * width + cx]
                if v != 0, let ink = Ink(rawValue: v - 1) { out.append(ArtPixel(minX + cx, minY + cy, ink)) }
            }
        }
        return out
    }

    /// The tight box around the painted cells (fine pixels, inclusive).
    public var bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var x0 = Int.max, y0 = Int.max, x1 = Int.min, y1 = Int.min
        for cy in 0..<height {
            for cx in 0..<width where cells[cy * width + cx] != 0 {
                x0 = min(x0, cx); x1 = max(x1, cx)
                y0 = min(y0, cy); y1 = max(y1, cy)
            }
        }
        guard x0 <= x1 else { return nil }
        return (minX + x0, minY + y0, minX + x1, minY + y1)
    }
}

/// Turns a `CharacterFrame` into pixels.
///
/// Aster is drawn from smooth shapes (ellipses, rounded rects, strokes) in a
/// 15×15 *unit* cell and rasterized at `detail` fine pixels per unit, so the
/// same art is crisp everywhere: 3 px per unit = one device pixel on the Touch
/// Bar, more on the Dock and in icons. The animator still thinks in units.
///
///     units 0–3    the starburst tuft on top of the hood (his signature)
///     units 2–12   coral hood and hoodie; the face sits in the hood opening
///                  (eyes at 6.6, mouth at 8.4), drawstrings below it
///     units 11–14  joggers and sneakers
///     unit  14     soft shadow
///
/// Pure function, no AppKit — rendered identically in the Touch Bar, on the
/// Dock, in the menu bar icon and in the tests.
public enum SpriteRenderer {
    /// The sprite cell, in art units (the grid the animator moves Aster on).
    public static let size = 15
    /// Fine pixels per unit when nobody asks for more: one device pixel on the
    /// Touch Bar (1.5 pt per unit on a 2× panel).
    public static let defaultDetail = 3
    /// Room around the cell for arms, effects and the outline (units).
    static let margin = 3

    // MARK: Scene

    /// The character standing on the ground plus its particles, in stage
    /// coordinates (fine pixels). `groundTop` is the stage row (units) where
    /// the sprite cell's top sits when standing on the ground.
    public static func scene(_ f: CharacterFrame, groundTop: Int, outline: Bool,
                             detail: Int = defaultDetail, extras: [ParticleSprite] = []) -> [ArtPixel] {
        layers(f, groundTop: groundTop, outline: outline, detail: detail, extras: extras).flatMap(\.pixels)
    }

    /// The scene as separate layers, bottom first: shadow, body, particles.
    public static func layers(_ f: CharacterFrame, groundTop: Int, outline: Bool,
                              detail: Int = defaultDetail, extras: [ParticleSprite] = []) -> [Raster] {
        let d = max(1, detail)
        var out: [Raster] = []
        if let shadow = shadowRaster(f, groundTop: groundTop, detail: d) { out.append(shadow) }
        let body = characterRaster(f, outline: outline, detail: d)
        let (dx, dy) = characterOffset(f, groundTop: groundTop, detail: d)
        var placed = Painter(raster: Raster(minX: body.minX + dx, minY: body.minY + dy,
                                            width: body.width, height: body.height), d: Double(d))
        placed.blit(body, dx: dx, dy: dy, clipY: groundClip(f, groundTop: groundTop, detail: d))
        out.append(placed.raster)
        for particle in f.particles + extras { out.append(particleRaster(particle, detail: d)) }
        return out
    }

    /// Where the sprite cell's origin lands on the stage (fine pixels).
    public static func characterOffset(_ f: CharacterFrame, groundTop: Int, detail: Int) -> (Int, Int) {
        ((f.x + f.tremble) * detail, (groundTop - f.lift + f.sink) * detail)
    }

    /// Fine-pixel row below which a sinking Aster is hidden (peekaboo), or nil.
    public static func groundClip(_ f: CharacterFrame, groundTop: Int, detail: Int) -> Int? {
        f.sink > 0 ? (groundTop + 14) * detail : nil
    }

    /// The soft shadow under his feet, or nil when he's sinking or flat.
    public static func shadowRaster(_ f: CharacterFrame, groundTop: Int, detail: Int) -> Raster? {
        guard f.shadow && f.sink == 0 && !f.pancake else { return nil }
        let d = max(1, detail)
        let x = f.x + f.tremble
        var p = Painter(raster: Raster(minX: (x + 2) * d, minY: (groundTop + 14) * d, width: 11 * d, height: d), d: Double(d))
        p.offX = Double(x)
        p.offY = Double(groundTop)
        let shrink = Double(min(2, f.lift / 2))
        p.fill(.shadow, .ellipse(7.5, 14.5, 4.55 - shrink, 0.42))
        return p.raster
    }

    /// One particle (heart, note, Z, bug…) in stage coordinates.
    public static func particleRaster(_ particle: ParticleSprite, detail: Int) -> Raster {
        let d = max(1, detail)
        var p = Painter(raster: Raster(minX: (particle.x - 1) * d, minY: (particle.y - 1) * d,
                                       width: (particle.glyph.width + 2) * d, height: (particle.glyph.height + 2) * d),
                        d: Double(d))
        drawGlyph(&p, particle.glyph, x: Double(particle.x), y: Double(particle.y), ink: particle.ink)
        return p.raster
    }

    // MARK: Character

    /// Character pixels in sprite-local fine coordinates (before x/lift/sink).
    public static func characterPixels(_ f: CharacterFrame, outline: Bool, detail: Int = defaultDetail) -> [ArtPixel] {
        characterRaster(f, outline: outline, detail: detail).pixels
    }

    /// The character alone, sprite-local: unit (0, 0) is fine pixel (0, 0).
    public static func characterRaster(_ f: CharacterFrame, outline: Bool, detail: Int = defaultDetail) -> Raster {
        let d = max(1, detail)
        let m = margin * d
        var p = Painter(raster: Raster(minX: -m, minY: -m, width: size * d + 2 * m, height: size * d + 2 * m), d: Double(d))
        p.mirror = f.mirrored

        if f.pancake {
            drawPancake(&p, f)
        } else {
            let b = Double(clamp(f.bodyDrop, -1, 2))
            // Gaze is in screen space; pre-flip it so mirroring lands it right.
            let gx = Double(clamp(f.mirrored ? -f.gazeX : f.gazeX, -1, 1))
            let gy = Double(clamp(f.gazeY, -1, 1))
            drawLegs(&p, f.legs, b: b)
            drawHoodie(&p, b: b)
            drawArms(&p, f, b: b)
            drawFace(&p, f, b: b, gx: gx, gy: gy)
            drawEyewear(&p, f.outfit.eyes, b: b, drop: Double(max(0, f.eyewearDrop)))
            drawHead(&p, f, b: b)
            drawHands(&p, f, b: b)
            if f.arms == .facepalm { drawFacepalm(&p, b: b) }
            drawEffects(&p, f, b: b)
        }

        // A thin rim so Aster reads on any background (about a fifth of a unit).
        if outline { p.addOutline(thickness: max(1, Int((Double(d) * 0.2).rounded()))) }
        return p.raster
    }

    // MARK: Hoodie

    /// The hood and hoodie: one soft silhouette with a slight peak on top.
    private static func hood(_ b: Double) -> Shape {
        Shape.ellipse(7.5, 6.5 + b, 5.5, 4.6)
            .union(.rect(2.0, 6.5 + b, 13.0, 11.75 + b, r: 1.1))
            .union(.polygon([(7.5, 1.55 + b), (5.4, 3.3 + b), (9.6, 3.3 + b)]))
    }

    private static let faceCenterY = 6.8

    private static func faceShape(_ b: Double) -> Shape {
        .ellipse(7.5, faceCenterY + b, 3.45, 2.5)
    }

    private static func drawHoodie(_ p: inout Painter, b: Double) {
        let hood = hood(b)
        p.fill(.body, hood)
        // Light from the top-left, shade along the right side and the hem.
        p.fill(.bodyLight, hood.minus(hood.moved(0.42, 0.42)).intersect(.rect(0, 0, 9, 8.2 + b)))
        p.fill(.bodyShade, hood.minus(hood.moved(-0.55, -0.5)))

        // The face sits in the hood opening; the hood's edge shades its top.
        let face = faceShape(b)
        p.fill(.bodyShade, Shape.ellipse(7.5, faceCenterY - 0.15 + b, 3.85, 2.9).minus(face))
        p.fill(.face, face)

        // Drawstrings with little cream tips.
        for (top, bottom) in [(6.3, 6.1), (8.7, 8.9)] {
            p.stroke(.bodyLight, [(top, 9.25 + b), (bottom, 10.45 + b)], r: 0.15)
            p.dot(.starCore, bottom, 10.6 + b, r: 0.21)
        }
    }

    // MARK: Legs

    private static func drawLegs(_ p: inout Painter, _ pose: LegPose, b: Double) {
        guard b < 2 else { return } // sitting: legs folded under
        let top = b < 0 ? 10.4 : 11.3
        func leg(_ x0: Double, _ x1: Double, to y1: Double = 13.1) {
            p.fill(.pants, .rect(x0, top, x1, y1, r: 0.3))
        }
        func shoe(_ x0: Double, _ x1: Double, lifted: Bool = false) {
            let y0 = lifted ? 11.85 : 12.85, y1 = lifted ? 12.95 : 13.95
            p.fill(.sneaker, .rect(x0, y0, x1, y1, r: 0.45))
            p.fill(.sole, Shape.rect(x0, y0, x1, y1, r: 0.45).below(y1 - 0.3))
        }
        switch pose {
        case .stand:
            leg(4.05, 5.95); leg(9.05, 10.95)
            shoe(3.0, 6.2); shoe(8.8, 12.0)
        case .walkA:
            leg(4.05, 5.95); leg(9.05, 10.95, to: 12.2)
            shoe(3.0, 6.2); shoe(8.8, 12.0, lifted: true)
        case .walkB:
            leg(9.05, 10.95); leg(4.05, 5.95, to: 12.2)
            shoe(8.8, 12.0); shoe(3.0, 6.2, lifted: true)
        case .tucked:
            shoe(3.0, 6.2, lifted: true); shoe(8.8, 12.0, lifted: true)
        case .dangle:
            leg(4.0, 5.2); leg(9.8, 11.0)
            shoe(2.9, 5.4); shoe(9.6, 12.1)
        case .hidden:
            break
        }
    }

    // MARK: Arms

    private static func mirrored(_ pts: [(Double, Double)]) -> [(Double, Double)] {
        pts.map { (15 - $0.0, $0.1) }
    }

    private static func drawArms(_ p: inout Painter, _ f: CharacterFrame, b: Double) {
        let pose = f.arms
        if pose == .typeA || pose == .typeB { return } // drawn over the laptop
        let down: [(Double, Double)] = [(2.2, 8.5), (1.45, 10.75)]
        var left = down, right = mirrored(down)
        var leftHand: (Double, Double)? = (1.4, 11.15)
        var rightHand: (Double, Double)? = (13.6, 11.15)
        switch pose {
        case .down, .typeA, .typeB:
            break
        case .facepalm:
            right = [(12.7, 8.9), (11.0, 7.2)]; rightHand = nil // the hand is on his face
        case .up:
            left = [(2.4, 8.3), (0.9, 5.7)]; right = mirrored(left)
            leftHand = (0.75, 5.2); rightHand = (14.25, 5.2)
        case .out:
            left = [(2.3, 8.9), (-0.1, 9.3)]; right = mirrored(left)
            leftHand = (-0.45, 9.35); rightHand = (15.45, 9.35)
        case .waveA:
            right = [(12.6, 8.3), (14.1, 5.8)]; rightHand = (14.35, 5.25)
        case .waveB:
            right = [(12.6, 8.6), (14.8, 7.5)]; rightHand = (15.35, 7.1)
        case .point:
            // Finger guns: arm straight out, index finger up.
            right = [(12.7, 8.9), (15.0, 9.25)]; rightHand = (15.35, 9.3)
            p.stroke(.bodyShade, [(15.55, 9.1 + b), (15.65, 8.05 + b)], r: 0.2)
        case .phone:
            left = [(2.4, 8.8), (4.6, 10.75)]; right = mirrored(left)
            leftHand = nil; rightHand = nil // drawn around the phone
        }
        let holdingCan = f.outfit.hands == .coffee && pose == .down
        let hood = hood(b)
        var arms: [([(Double, Double)], (Double, Double)?)] = [(left, leftHand)]
        if !holdingCan { arms.append((right, rightHand)) }
        for (arm, hand) in arms {
            let (a, c) = (arm[0], arm[1])
            let sleeve = Shape.capsule(a.0, a.1 + b, c.0, c.1 + b, 0.5)
            // A crease where the sleeve meets the hoodie.
            p.fill(.bodyShade, Shape.capsule(a.0, a.1 + b, c.0, c.1 + b, 0.68).minus(sleeve).intersect(hood))
            p.fill(.body, sleeve)
            if let hand { p.dot(.bodyShade, hand.0, hand.1 + b, r: 0.56) }
        }
    }

    // MARK: Face

    private static let eyeLeftX = 5.3, eyeRightX = 9.7, eyeY = 6.6

    private static func drawFace(_ p: inout Painter, _ f: CharacterFrame, b: Double, gx: Double, gy: Double) {
        let y = eyeY + b
        let followsGaze: Bool
        switch f.eyes {
        case .open, .wide, .sleepy, .half: followsGaze = true
        default: followsGaze = false
        }
        let ox = followsGaze ? gx * 0.45 : 0
        let oy = followsGaze ? gy * 0.35 : 0
        if f.eyes == .side {
            // Both eyes glance the same way.
            drawEye(&p, .side, cx: eyeLeftX, cy: y, left: true)
            drawEye(&p, .side, cx: eyeRightX, cy: y, left: true)
        } else {
            drawEye(&p, f.eyes, cx: eyeLeftX + ox, cy: y + oy, left: true)
            drawEye(&p, f.eyes, cx: eyeRightX + ox, cy: y + oy, left: false)
        }

        // Brows: short strokes above the eyes, defined for the left eye
        // (+x points toward the middle of the face) and mirrored.
        let by = y - 1.15
        func brow(_ pts: [(Double, Double)], left: Bool) {
            let cx = left ? eyeLeftX : eyeRightX
            p.stroke(.brow, pts.map { (cx + (left ? $0.0 : -$0.0), by + $0.1) }, r: 0.13)
        }
        switch f.brows {
        case .none: break
        case .angry:
            for left in [true, false] { brow([(-0.6, -0.22), (0.55, 0.2)], left: left) }
        case .worried:
            for left in [true, false] { brow([(-0.6, 0.2), (0.55, -0.22)], left: left) }
        case .flat:
            for left in [true, false] { brow([(-0.6, 0), (0.6, 0)], left: left) }
        case .raised:
            for left in [true, false] { brow([(-0.6, -0.1), (0, -0.4), (0.6, -0.1)], left: left) }
        case .quizzical:
            brow([(-0.6, 0), (0.6, 0)], left: true)
            brow([(-0.6, -0.4), (0, -0.7), (0.6, -0.4)], left: false)
        }

        if f.blush {
            p.fill(.blush, .ellipse(4.6, 8.05 + b, 0.5, 0.28))
            p.fill(.blush, .ellipse(10.4, 8.05 + b, 0.5, 0.28))
        }

        // Mouth: relaxed by default, a lopsided smirk when he's pleased.
        let my = 8.4 + b
        switch f.mouth {
        case .hidden: break
        case .smallSmile:
            p.stroke(.mouth, [(6.95, my - 0.1), (7.5, my + 0.12), (8.05, my - 0.1)], r: 0.13)
        case .smile:
            p.stroke(.mouth, [(6.65, my - 0.1), (7.5, my + 0.18), (8.45, my - 0.28)], r: 0.13)
        case .smirk, .cat:
            p.stroke(.mouth, [(6.55, my + 0.08), (7.6, my + 0.08), (8.5, my - 0.32)], r: 0.13)
        case .open:
            p.fill(.mouth, Shape.ellipse(7.5, my - 0.1, 0.78, 0.6).below(my - 0.25))
            p.fill(.tongue, .ellipse(7.6, my + 0.3, 0.4, 0.18))
        case .o:
            p.fill(.mouth, .ellipse(7.5, my, 0.32, 0.38))
        case .flat:
            p.stroke(.mouth, [(6.85, my), (8.15, my)], r: 0.13)
        case .frown:
            p.stroke(.mouth, [(6.8, my + 0.22), (7.5, my - 0.12), (8.2, my + 0.22)], r: 0.13)
        case .wavy:
            p.stroke(.mouth, [(6.4, my + 0.1), (6.95, my - 0.15), (7.5, my + 0.1), (8.05, my - 0.15), (8.6, my + 0.1)], r: 0.12)
        case .yawn:
            p.fill(.mouth, .ellipse(7.5, my, 0.55, 0.62))
            p.fill(.tongue, Shape.ellipse(7.5, my, 0.55, 0.62).intersect(.ellipse(7.5, my + 0.55, 0.42, 0.3)))
        }
    }

    /// One eye centered at (cx, cy). `left` = the eye on the sprite's left.
    private static func drawEye(_ p: inout Painter, _ style: EyeStyle, cx: Double, cy: Double, left: Bool) {
        let s: Double = left ? 1 : -1 // toward the middle of the face
        switch style {
        case .open:
            // Relaxed, half-lidded and cool — with a little shine.
            p.fill(.eye, Shape.ellipse(cx, cy, 0.6, 0.72).below(cy - 0.24))
            p.stroke(.eye, [(cx - 0.72, cy - 0.24), (cx + 0.72, cy - 0.24)], r: 0.13)
            p.dot(.shine, cx - 0.2, cy + 0.04, r: 0.19)
        case .wide:
            p.fill(.eye, .ellipse(cx, cy - 0.1, 0.66, 0.86))
            p.dot(.shine, cx - 0.22, cy - 0.4, r: 0.22)
            p.dot(.shine, cx + 0.2, cy + 0.25, r: 0.1)
        case .closed:
            p.stroke(.eye, [(cx - 0.62, cy + 0.1), (cx, cy + 0.42), (cx + 0.62, cy + 0.1)], r: 0.14)
        case .sleepy:
            p.fill(.eye, Shape.ellipse(cx, cy + 0.2, 0.58, 0.5).below(cy + 0.16))
            p.stroke(.eyeDim, [(cx - 0.74, cy + 0.12), (cx + 0.74, cy + 0.12)], r: 0.16)
        case .half:
            p.fill(.eye, Shape.ellipse(cx, cy, 0.6, 0.66).below(cy - 0.02))
            p.stroke(.eye, [(cx - 0.72, cy - 0.04), (cx + 0.72, cy - 0.04)], r: 0.13)
            p.dot(.shine, cx - 0.2, cy + 0.22, r: 0.16)
        case .happy:
            p.stroke(.eye, [(cx - 0.62, cy + 0.25), (cx, cy - 0.3), (cx + 0.62, cy + 0.25)], r: 0.15)
        case .laugh:
            p.stroke(.eye, [(cx - s * 0.5, cy - 0.45), (cx + s * 0.42, cy), (cx - s * 0.5, cy + 0.45)], r: 0.15)
        case .dizzy:
            p.stroke(.eye, [(cx - 0.48, cy - 0.48), (cx + 0.48, cy + 0.48)], r: 0.13)
            p.stroke(.eye, [(cx - 0.48, cy + 0.48), (cx + 0.48, cy - 0.48)], r: 0.13)
        case .heart:
            p.fill(.hype, .heart(cx, cy, 0.62))
            p.dot(.shine, cx - 0.3, cy - 0.25, r: 0.14)
        case .side:
            let eye = Shape.ellipse(cx, cy, 0.6, 0.66).below(cy - 0.02)
            p.fill(.eyeDim, eye)
            p.fill(.eye, Shape.circle(cx + 0.28, cy + 0.2, 0.4).intersect(eye))
            p.stroke(.eye, [(cx - 0.72, cy - 0.04), (cx + 0.72, cy - 0.04)], r: 0.13)
        }
    }

    private static func drawFacepalm(_ p: inout Painter, b: Double) {
        // Same tone as his other hands, so it reads against the coral face.
        let hand = Shape.ellipse(10.0, 6.35 + b, 1.3, 1.0)
        p.fill(.bodyShade, hand)
        p.fill(.bodyLight, hand.minus(hand.moved(0.25, 0.25)))
        for y in [6.0, 6.6] { p.stroke(.brow, [(9.1, y + b), (10.7, y + b)], r: 0.07) }
    }

    // MARK: Accessories

    private static func drawEyewear(_ p: inout Painter, _ accessory: Accessory?, b: Double, drop: Double) {
        let y = eyeY + b - drop
        switch accessory {
        case .glasses:
            for cx in [eyeLeftX, eyeRightX] {
                let outer = Shape.rect(cx - 0.98, y - 0.88, cx + 0.98, y + 0.8, r: 0.4)
                p.fill(.rim, outer.minus(.rect(cx - 0.74, y - 0.64, cx + 0.74, y + 0.56, r: 0.25)))
            }
            p.stroke(.rim, [(eyeLeftX + 0.98, y - 0.3), (eyeRightX - 0.98, y - 0.3)], r: 0.12)
        case .shades:
            p.fill(.frame, .rect(eyeLeftX - 1.15, y - 0.8, eyeRightX + 1.15, y - 0.46, r: 0.14))
            for cx in [eyeLeftX, eyeRightX] {
                p.fill(.lens, .rect(cx - 1.0, y - 0.62, cx + 1.0, y + 0.55, r: 0.35))
                p.stroke(.glint, [(cx - 0.62, y + 0.08), (cx - 0.25, y - 0.32)], r: 0.09)
            }
        default:
            break
        }
    }

    private static func drawHead(_ p: inout Painter, _ f: CharacterFrame, b: Double) {
        var showStar = true
        switch f.outfit.head {
        case .headphones:
            let band = Shape.ellipse(7.5, 6.4 + b, 6.0, 4.85).minus(.ellipse(7.5, 6.4 + b, 5.55, 4.4))
            p.fill(.phones, band.above(6.0 + b))
            for cx in [1.7, 13.3] {
                p.fill(.phones, .rect(cx - 0.95, 5.0 + b, cx + 0.95, 8.2 + b, r: 0.5))
                p.fill(.phonesAccent, .rect(cx - 0.32, 5.75 + b, cx + 0.32, 7.45 + b, r: 0.3))
            }
        case .partyHat:
            // A backwards snapback over the hood.
            showStar = false
            p.fill(.hatA, Shape.ellipse(7.5, 3.0 + b, 3.0, 1.95).above(3.35 + b))
            p.fill(.hatB, .rect(2.3, 2.85 + b, 5.2, 3.45 + b, r: 0.3))
            p.fill(.hatB, .rect(4.5, 3.0 + b, 10.5, 3.45 + b, r: 0.15))
            p.stroke(.hatB, [(7.5, 1.4 + b), (7.5, 2.9 + b)], r: 0.07)
            p.dot(.hatPom, 7.5, 1.15 + b, r: 0.3)
        case .nightcap:
            // Hood pulled down over the eyes for a nap.
            let cover = Shape.ellipse(7.5, faceCenterY + b, 3.9, 2.95).above(7.15 + b)
            p.fill(.body, cover)
            p.fill(.bodyLight, cover.minus(cover.moved(0, -0.3)))
            p.stroke(.bodyShade, [(4.0, 7.15 + b), (11.0, 7.15 + b)], r: 0.14)
        default:
            break
        }
        guard showStar else { return }
        let dim = f.star == .dim
        p.fill(dim ? .starDim : .star, .star4(7.5, 1.45 + b, outer: f.star == .cross ? 1.6 : 1.5, inner: 0.45,
                                                diagonal: f.star == .cross))
        p.dot(dim ? .starDim : .starCore, 7.5, 1.45 + b, r: 0.4)
    }

    private static func drawHands(_ p: inout Painter, _ f: CharacterFrame, b: Double) {
        switch f.outfit.hands {
        case .coffee:
            // An energy can with a coral stripe.
            let can = Shape.rect(13.05, 7.3 + b, 15.05, 11.15 + b, r: 0.35)
            p.fill(.cup, can)
            p.fill(.coffee, can.above(7.85 + b))
            p.fill(.body, can.intersect(.rect(13, 9.0 + b, 15.1, 9.6 + b)))
            if f.arms == .down {
                p.fill(.body, .capsule(12.7, 8.5 + b, 13.3, 9.9 + b, 0.5))
                p.fill(.bodyShade, .ellipse(13.5, 10.25 + b, 0.62, 0.55))
            }
        case .laptop:
            p.fill(.laptop, .rect(3.9, 8.9, 11.1, 12.05, r: 0.35))
            p.fill(.screenGlow, .star4(7.5, 10.45, outer: 0.62, inner: 0.2, diagonal: false))
            p.fill(.laptopDark, .rect(2.9, 11.95, 12.1, 12.65, r: 0.2))
            let hands: [(Double, Double)]
            switch f.arms {
            case .typeA: hands = [(3.6, 11.5), (11.4, 10.85)]
            case .typeB: hands = [(3.6, 10.85), (11.4, 11.5)]
            default: hands = []
            }
            for (i, hand) in hands.enumerated() {
                let shoulder = i == 0 ? (2.4, 8.9 + b) : (12.6, 8.9 + b)
                p.fill(.body, .capsule(shoulder.0, shoulder.1, hand.0, hand.1, 0.45))
                p.dot(.bodyShade, hand.0, hand.1, r: 0.52)
            }
        default:
            break
        }
        if f.arms == .phone {
            // A phone glowing in both hands.
            p.fill(.phones, .rect(5.45, 9.8 + b, 9.55, 11.6 + b, r: 0.3))
            p.fill(.phoneScreen, .rect(5.7, 10.02 + b, 9.3, 11.38 + b, r: 0.2))
            p.dot(.bodyShade, 5.25, 11.05 + b, r: 0.55)
            p.dot(.bodyShade, 9.75, 11.05 + b, r: 0.55)
        }
    }

    // MARK: Effects

    private static func drawEffects(_ p: inout Painter, _ f: CharacterFrame, b: Double) {
        if f.sweat {
            p.fill(.sweat, Shape.circle(12.55, 4.35 + b, 0.42)
                .union(.polygon([(12.55, 3.3 + b), (12.16, 4.25 + b), (12.94, 4.25 + b)])))
        }
        if f.anger { drawAngerMark(&p, cx: 12.5, cy: 1.3 + b, size: 0.85) }
        if f.thinkingDots > 0 {
            for (i, x) in [11.5, 13.5, 15.5].enumerated() where i < f.thinkingDots {
                p.dot(.sparkle, x, 1.5 + b, r: 0.42)
            }
        }
        if let phase = f.dizzyPhase {
            let ring: [(Double, Double)] = [(1, 2), (4, 0), (8, -1), (12, 0), (14, 2), (7, -2)]
            for k in [phase, phase + 3] {
                let (x, y) = ring[((k % ring.count) + ring.count) % ring.count]
                p.fill(.sparkle, .star4(x + 0.5, y + 0.5 + b, outer: 0.75, inner: 0.24, diagonal: false))
            }
        }
    }

    private static func drawAngerMark(_ p: inout Painter, cx: Double, cy: Double, size: Double, ink: Ink = .anger) {
        for (sx, sy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
            p.stroke(ink, [(cx + sx * size * 0.26, cy + sy * size), (cx + sx * size * 0.26, cy + sy * size * 0.26),
                           (cx + sx * size, cy + sy * size * 0.26)], r: 0.14)
        }
    }

    /// Knocked flat: a heap of hoodie with dizzy eyes.
    private static func drawPancake(_ p: inout Painter, _ f: CharacterFrame) {
        p.fill(.sneaker, .rect(0.4, 13.0, 2.8, 14.0, r: 0.45))
        p.fill(.sneaker, .rect(12.2, 13.0, 14.6, 14.0, r: 0.45))
        let heap = Shape.ellipse(7.5, 12.3, 6.4, 1.85).union(.rect(1.1, 12.3, 13.9, 14.0, r: 0.6))
        p.fill(.body, heap)
        p.fill(.bodyLight, heap.minus(heap.moved(0.4, 0.4)).above(12.2))
        p.fill(.bodyShade, heap.minus(heap.moved(0, -0.45)))
        let face = Shape.ellipse(7.5, 11.95, 3.3, 0.95)
        p.fill(.bodyShade, Shape.ellipse(7.5, 11.85, 3.65, 1.25).minus(face))
        p.fill(.face, face)
        for cx in [6.0, 9.0] {
            p.stroke(.eye, [(cx - 0.32, 11.62), (cx + 0.32, 12.28)], r: 0.1)
            p.stroke(.eye, [(cx - 0.32, 12.28), (cx + 0.32, 11.62)], r: 0.1)
        }
        p.fill(.starDim, .star4(7.5, 9.7, outer: 1.2, inner: 0.36, diagonal: false))
        if let phase = f.dizzyPhase {
            let ring: [(Double, Double)] = [(2, 8), (5, 6), (9, 6), (12, 8)]
            let (x, y) = ring[((phase % 4) + 4) % 4]
            p.fill(.sparkle, .star4(x + 0.5, y + 0.5, outer: 0.75, inner: 0.24, diagonal: false))
        }
    }

    // MARK: Particles

    /// Smooth versions of the particle glyphs, drawn in the glyph's own box.
    private static func drawGlyph(_ p: inout Painter, _ glyph: Glyph, x: Double, y: Double, ink: Ink) {
        func at(_ dx: Double, _ dy: Double) -> (Double, Double) { (x + dx, y + dy) }
        switch glyph {
        case .dot:
            p.dot(ink, x + 0.5, y + 0.5, r: 0.48)
        case .dash:
            p.stroke(ink, [at(0.45, 0.5), at(1.55, 0.5)], r: 0.38)
        case .zSmall:
            p.stroke(ink, [at(0.4, 0.45), at(2.6, 0.45), at(0.4, 2.55), at(2.6, 2.55)], r: 0.3)
        case .zBig:
            p.stroke(ink, [at(0.45, 0.5), at(3.55, 0.5), at(0.45, 3.5), at(3.55, 3.5)], r: 0.36)
        case .heartSmall:
            p.fill(ink, .polygon([at(1.5, 0.05), at(2.95, 1.5), at(1.5, 2.95), at(0.05, 1.5)]))
        case .heartBig:
            p.fill(ink, .heart(x + 2.5, y + 1.6, 1.25))
        case .note:
            p.fill(ink, .ellipse(x + 1.2, y + 3.0, 1.1, 0.82))
            p.stroke(ink, [at(2.05, 3.0), at(2.05, 0.45), at(3.55, 0.95)], r: 0.3)
        case .question:
            p.stroke(ink, [at(0.75, 1.05), at(1.25, 0.45), at(2.55, 0.45), at(3.3, 1.1), at(3.1, 1.8),
                           at(2.45, 2.3), at(2.45, 3.0)], r: 0.34)
            p.dot(ink, x + 2.45, y + 4.45, r: 0.42)
        case .exclamation:
            p.stroke(ink, [at(0.5, 0.5), at(0.5, 2.8)], r: 0.42)
            p.dot(ink, x + 0.5, y + 4.45, r: 0.44)
        case .sparklePlus:
            p.fill(ink, .star4(x + 1.5, y + 1.5, outer: 1.5, inner: 0.42, diagonal: false))
        case .sparkleCross:
            p.fill(ink, .star4(x + 1.5, y + 1.5, outer: 1.6, inner: 0.42, diagonal: true))
        case .drop:
            p.fill(ink, Shape.circle(x + 1.5, y + 1.95, 0.95).union(.polygon([at(1.5, 0.05), at(0.62, 1.6), at(2.38, 1.6)])))
        case .bugA, .bugB:
            p.fill(ink, .ellipse(x + 2.0, y + 1.15, 1.6, 0.9))
            let legs: [[(Double, Double)]] = glyph == .bugA
                ? [[at(0.9, 1.6), at(0.35, 2.6)], [at(3.1, 1.6), at(3.65, 2.6)]]
                : [[at(1.4, 1.8), at(1.4, 2.65)], [at(2.6, 1.8), at(2.6, 2.65)]]
            for leg in legs { p.stroke(ink, leg, r: 0.22) }
        case .speechHint:
            let bubble = Shape.rect(x + 0.05, y + 0.05, x + 4.95, y + 2.95, r: 0.8)
                .union(.polygon([at(0.9, 2.5), at(2.0, 2.5), at(0.8, 3.95)]))
            let dots = Shape.circle(x + 1.5, y + 1.5, 0.3).union(.circle(x + 2.5, y + 1.5, 0.3)).union(.circle(x + 3.5, y + 1.5, 0.3))
            p.fill(ink, bubble.minus(dots))
        case .angerMark:
            drawAngerMark(&p, cx: x + 1.5, cy: y + 1.5, size: 1.2, ink: ink)
        }
    }

    // MARK: Helpers

    private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(hi, max(lo, v)) }
}

// MARK: - Shapes

/// A region in unit space: a bounding box plus an inside test.
struct Shape {
    var x0: Double, y0: Double, x1: Double, y1: Double
    let contains: (Double, Double) -> Bool

    static func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Shape {
        Shape(x0: cx - rx, y0: cy - ry, x1: cx + rx, y1: cy + ry) { x, y in
            let dx = (x - cx) / rx, dy = (y - cy) / ry
            return dx * dx + dy * dy <= 1
        }
    }

    static func circle(_ cx: Double, _ cy: Double, _ r: Double) -> Shape { ellipse(cx, cy, r, r) }

    /// A rectangle with rounded corners of radius `r`.
    static func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, r: Double = 0) -> Shape {
        let rr = max(0, min(r, (x1 - x0) / 2, (y1 - y0) / 2))
        return Shape(x0: x0, y0: y0, x1: x1, y1: y1) { x, y in
            guard x >= x0, x <= x1, y >= y0, y <= y1 else { return false }
            guard rr > 0 else { return true }
            let dx = x - min(max(x, x0 + rr), x1 - rr), dy = y - min(max(y, y0 + rr), y1 - rr)
            return dx * dx + dy * dy <= rr * rr
        }
    }

    /// A segment with round ends, `r` thick on each side.
    static func capsule(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ r: Double) -> Shape {
        let vx = bx - ax, vy = by - ay, len2 = max(1e-9, vx * vx + vy * vy)
        return Shape(x0: min(ax, bx) - r, y0: min(ay, by) - r, x1: max(ax, bx) + r, y1: max(ay, by) + r) { x, y in
            let t = min(1, max(0, ((x - ax) * vx + (y - ay) * vy) / len2))
            let dx = x - (ax + t * vx), dy = y - (ay + t * vy)
            return dx * dx + dy * dy <= r * r
        }
    }

    static func polyline(_ pts: [(Double, Double)], r: Double) -> Shape {
        guard let first = pts.first else { return .empty }
        var shape = capsule(first.0, first.1, first.0, first.1, r)
        for (a, b) in zip(pts, pts.dropFirst()) { shape = shape.union(capsule(a.0, a.1, b.0, b.1, r)) }
        return shape
    }

    static func polygon(_ pts: [(Double, Double)]) -> Shape {
        guard !pts.isEmpty else { return .empty }
        let xs = pts.map(\.0), ys = pts.map(\.1)
        return Shape(x0: xs.min()!, y0: ys.min()!, x1: xs.max()!, y1: ys.max()!) { x, y in
            var inside = false
            var j = pts.count - 1
            for i in 0..<pts.count {
                let (xi, yi) = pts[i], (xj, yj) = pts[j]
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
                j = i
            }
            return inside
        }
    }

    /// A four-pointed sparkle (Claude's starburst, simplified).
    static func star4(_ cx: Double, _ cy: Double, outer: Double, inner: Double, diagonal: Bool) -> Shape {
        let turn = diagonal ? Double.pi / 4 : 0
        let pts: [(Double, Double)] = (0..<8).map { i in
            let angle = Double(i) * .pi / 4 + turn - .pi / 2
            let radius = i % 2 == 0 ? outer : inner
            return (cx + cos(angle) * radius, cy + sin(angle) * radius)
        }
        return polygon(pts)
    }

    /// A heart centered on (cx, cy), about 2×size wide.
    static func heart(_ cx: Double, _ cy: Double, _ size: Double) -> Shape {
        circle(cx - 0.45 * size, cy - 0.25 * size, 0.52 * size)
            .union(circle(cx + 0.45 * size, cy - 0.25 * size, 0.52 * size))
            .union(polygon([(cx - 0.95 * size, cy - 0.1 * size), (cx + 0.95 * size, cy - 0.1 * size), (cx, cy + 0.95 * size)]))
    }

    static let empty = Shape(x0: 0, y0: 0, x1: -1, y1: -1) { _, _ in false }

    func union(_ o: Shape) -> Shape {
        let a = contains, b = o.contains
        return Shape(x0: min(x0, o.x0), y0: min(y0, o.y0), x1: max(x1, o.x1), y1: max(y1, o.y1)) { x, y in a(x, y) || b(x, y) }
    }

    func minus(_ o: Shape) -> Shape {
        let a = contains, b = o.contains
        return Shape(x0: x0, y0: y0, x1: x1, y1: y1) { x, y in a(x, y) && !b(x, y) }
    }

    func intersect(_ o: Shape) -> Shape {
        let a = contains, b = o.contains
        return Shape(x0: max(x0, o.x0), y0: max(y0, o.y0), x1: min(x1, o.x1), y1: min(y1, o.y1)) { x, y in a(x, y) && b(x, y) }
    }

    func moved(_ dx: Double, _ dy: Double) -> Shape {
        let a = contains
        return Shape(x0: x0 + dx, y0: y0 + dy, x1: x1 + dx, y1: y1 + dy) { x, y in a(x - dx, y - dy) }
    }

    /// Only the part at or above `y` (screen y grows downward).
    func above(_ limit: Double) -> Shape {
        let a = contains
        return Shape(x0: x0, y0: y0, x1: x1, y1: min(y1, limit)) { x, y in y <= limit && a(x, y) }
    }

    /// Only the part at or below `y`.
    func below(_ limit: Double) -> Shape {
        let a = contains
        return Shape(x0: x0, y0: max(y0, limit), x1: x1, y1: y1) { x, y in y >= limit && a(x, y) }
    }
}

// MARK: - Painter

/// Rasterizes shapes into a `Raster`, sampling each fine pixel at its center.
/// Later paint wins. `mirror` flips the sprite cell left↔right.
struct Painter {
    var raster: Raster
    let d: Double
    /// Unit offset added to shape coordinates before rasterizing.
    var offX = 0.0
    var offY = 0.0
    var mirror = false

    init(raster: Raster, d: Double) {
        self.raster = raster
        self.d = d
    }

    /// The thinnest stroke that still reads: a little over one fine pixel.
    private var minRadius: Double { 0.58 / d }

    mutating func fill(_ ink: Ink, _ shape: Shape) {
        guard shape.x0 <= shape.x1, shape.y0 <= shape.y1 else { return }
        let (bx0, bx1) = mirror ? (Double(SpriteRenderer.size) - shape.x1, Double(SpriteRenderer.size) - shape.x0)
                                : (shape.x0, shape.x1)
        let x0 = max(raster.minX, Int(((bx0 + offX) * d).rounded(.down)))
        let x1 = min(raster.minX + raster.width - 1, Int(((bx1 + offX) * d).rounded(.up)))
        let y0 = max(raster.minY, Int(((shape.y0 + offY) * d).rounded(.down)))
        let y1 = min(raster.minY + raster.height - 1, Int(((shape.y1 + offY) * d).rounded(.up)))
        guard x0 <= x1, y0 <= y1 else { return }
        let value = ink.rawValue + 1
        let size = Double(SpriteRenderer.size)
        for fy in y0...y1 {
            let uy = (Double(fy) + 0.5) / d - offY
            let row = (fy - raster.minY) * raster.width - raster.minX
            for fx in x0...x1 {
                let ux = (Double(fx) + 0.5) / d - offX
                if shape.contains(mirror ? size - ux : ux, uy) { raster.cells[row + fx] = value }
            }
        }
    }

    mutating func stroke(_ ink: Ink, _ pts: [(Double, Double)], r: Double) {
        fill(ink, .polyline(pts, r: max(r, minRadius)))
    }

    mutating func dot(_ ink: Ink, _ x: Double, _ y: Double, r: Double) {
        fill(ink, .circle(x, y, max(r, minRadius)))
    }

    /// Copies the painted cells of `src`, shifted by (dx, dy) fine pixels.
    /// Rows at or below `clipY` are dropped.
    mutating func blit(_ src: Raster, dx: Int, dy: Int, clipY: Int?) {
        for sy in 0..<src.height {
            let y = src.minY + sy + dy
            if let clipY, y >= clipY { break }
            let ry = y - raster.minY
            guard ry >= 0, ry < raster.height else { continue }
            for sx in 0..<src.width {
                let v = src.cells[sy * src.width + sx]
                guard v != 0 else { continue }
                let rx = src.minX + sx + dx - raster.minX
                guard rx >= 0, rx < raster.width else { continue }
                raster.cells[ry * raster.width + rx] = v
            }
        }
    }

    /// A rim `thickness` fine pixels wide around everything painted so far.
    mutating func addOutline(thickness t: Int) {
        let w = raster.width, h = raster.height
        let src = raster.cells
        var offsets: [(Int, Int)] = []
        for oy in -t...t {
            for ox in -t...t where (ox != 0 || oy != 0) && ox * ox + oy * oy <= t * t { offsets.append((ox, oy)) }
        }
        let value = Ink.outline.rawValue + 1
        for y in 0..<h {
            for x in 0..<w where src[y * w + x] != 0 {
                for (ox, oy) in offsets {
                    let nx = x + ox, ny = y + oy
                    guard nx >= 0, ny >= 0, nx < w, ny < h, src[ny * w + nx] == 0 else { continue }
                    raster.cells[ny * w + nx] = value
                }
            }
        }
    }
}
