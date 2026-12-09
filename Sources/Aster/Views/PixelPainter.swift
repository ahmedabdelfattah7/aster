import AppKit
import AsterAnimation
import AsterCharacter

/// Draws Aster into a Core Graphics context. The renderer paints a fine grid
/// (several pixels per art unit); each layer becomes one bitmap, drawn at one
/// device pixel per fine pixel so the art stays sharp at any size.
enum PixelPainter {
    private static var lightCache: [Ink: CGColor] = [:]
    private static var darkCache: [Ink: CGColor] = [:]

    static func color(_ ink: Ink, dark: Bool) -> CGColor {
        if let cached = (dark ? darkCache : lightCache)[ink] { return cached }
        let c = Palette.color(ink, dark: dark)
        let cg = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
        if dark { darkCache[ink] = cg } else { lightCache[ink] = cg }
        return cg
    }

    /// Premultiplied RGBA bytes per ink, indexed by `ink.rawValue`.
    private static func lookup(dark: Bool) -> [(UInt8, UInt8, UInt8, UInt8)] {
        Ink.allCases.map { ink in
            let c = Palette.color(ink, dark: dark)
            func byte(_ v: Double) -> UInt8 { UInt8(max(0, min(255, (v * c.a * 255).rounded()))) }
            return (byte(c.r), byte(c.g), byte(c.b), UInt8(max(0, min(255, (c.a * 255).rounded()))))
        }
    }

    private static let lightLookup = lookup(dark: false)
    private static let darkLookup = lookup(dark: true)
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    static func image(of raster: Raster, dark: Bool) -> CGImage? {
        let w = raster.width, h = raster.height
        guard w > 0, h > 0 else { return nil }
        let table = dark ? darkLookup : lightLookup
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for (i, v) in raster.cells.enumerated() where v != 0 {
            let c = table[Int(v) - 1]
            bytes[i * 4] = c.0
            bytes[i * 4 + 1] = c.1
            bytes[i * 4 + 2] = c.2
            bytes[i * 4 + 3] = c.3
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Draws an image whose cell (0, 0) is fine pixel (`minX`, `minY`).
    /// `ctx` must be in a flipped (y-down) coordinate system.
    private static func draw(_ image: CGImage, minX: Int, minY: Int, in ctx: CGContext, origin: CGPoint,
                             pixelSize: CGFloat, smooth: Bool) {
        let rect = CGRect(x: origin.x + CGFloat(minX) * pixelSize, y: origin.y + CGFloat(minY) * pixelSize,
                          width: CGFloat(image.width) * pixelSize, height: CGFloat(image.height) * pixelSize)
        ctx.saveGState()
        ctx.interpolationQuality = smooth ? .high : .none
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    static func draw(_ raster: Raster, in ctx: CGContext, origin: CGPoint, pixelSize: CGFloat, dark: Bool,
                     smooth: Bool = false) {
        guard let image = image(of: raster, dark: dark) else { return }
        draw(image, minX: raster.minX, minY: raster.minY, in: ctx, origin: origin, pixelSize: pixelSize, smooth: smooth)
    }

    /// Device pixels per point in `ctx` (2 on Retina screens and the Touch Bar).
    static func deviceScale(_ ctx: CGContext) -> CGFloat {
        let t = ctx.userSpaceToDeviceSpaceTransform
        return max(1, hypot(t.a, t.b).rounded())
    }

    /// Fine pixels per art unit for a given size: one per device pixel.
    static func detail(unitScale: CGFloat, in ctx: CGContext, maxDetail: Int = 12) -> Int {
        min(maxDetail, max(2, Int((unitScale * deviceScale(ctx)).rounded())))
    }

    /// The whole scene — shadow, Aster, particles — with `unitScale` points per
    /// art unit, stage (0, 0) at `origin`.
    static func drawScene(_ f: CharacterFrame, groundTop: Int, outline: Bool, extras: [ParticleSprite] = [],
                          in ctx: CGContext, origin: CGPoint, unitScale: CGFloat, dark: Bool, maxDetail: Int = 12) {
        let d = detail(unitScale: unitScale, in: ctx, maxDetail: maxDetail)
        let px = unitScale / CGFloat(d)
        if let shadow = SpriteRenderer.shadowRaster(f, groundTop: groundTop, detail: d) {
            draw(shadow, in: ctx, origin: origin, pixelSize: px, dark: dark)
        }
        if let body = characterImage(f, outline: outline, detail: d, dark: dark) {
            let (dx, dy) = SpriteRenderer.characterOffset(f, groundTop: groundTop, detail: d)
            ctx.saveGState()
            if let clip = SpriteRenderer.groundClip(f, groundTop: groundTop, detail: d) {
                // Peekaboo: hide whatever is below the ground.
                ctx.clip(to: CGRect(x: -10_000, y: -10_000, width: 20_000, height: origin.y + CGFloat(clip) * px + 10_000))
            }
            draw(body.image, minX: body.minX + dx, minY: body.minY + dy, in: ctx, origin: origin, pixelSize: px, smooth: false)
            ctx.restoreGState()
        }
        for particle in f.particles + extras {
            draw(SpriteRenderer.particleRaster(particle, detail: d), in: ctx, origin: origin, pixelSize: px, dark: dark)
        }
    }

    // MARK: Character cache

    /// Rendering the character is the expensive part, and he mostly cycles
    /// through a few looks (breathing, blinking, walking), so recent ones are
    /// kept — keyed by everything except where he stands.
    private struct Cached {
        let pose: CharacterFrame
        let detail: Int
        let outline: Bool
        let dark: Bool
        let image: CGImage
        let minX: Int
        let minY: Int
    }

    private static var cache: [Cached] = []
    private static let cacheLimit = 48

    private static func characterImage(_ f: CharacterFrame, outline: Bool, detail: Int, dark: Bool) -> Cached? {
        var pose = f
        pose.x = 0
        pose.lift = 0
        pose.sink = 0
        pose.tremble = 0
        pose.shadow = true
        pose.particles = []
        if let hit = cache.first(where: { $0.detail == detail && $0.outline == outline && $0.dark == dark && $0.pose == pose }) {
            return hit
        }
        let raster = SpriteRenderer.characterRaster(pose, outline: outline, detail: detail)
        guard let image = image(of: raster, dark: dark) else { return nil }
        let entry = Cached(pose: pose, detail: detail, outline: outline, dark: dark, image: image,
                           minX: raster.minX, minY: raster.minY)
        cache.append(entry)
        if cache.count > cacheLimit { cache.removeFirst(cache.count - cacheLimit) }
        return entry
    }

    // MARK: Icons

    /// A small image of Aster — used for the menu bar and app icon.
    static func image(face: Face, outfit: Outfit = Outfit(), pointSize: CGFloat, outline: Bool, dark: Bool = false,
                      configure: ((inout CharacterFrame) -> Void)? = nil) -> NSImage {
        let animator = Animator(stage: Stage(width: 15, height: 15), seed: 7)
        animator.apply(.mood(face))
        var f = animator.frame()
        f.x = 0
        f.particles = []
        f.shadow = false
        f.outfit = outfit
        f.bodyDrop = face == .sleeping ? 2 : 0
        f.tremble = 0
        configure?(&f)
        // Render generously and let Core Graphics scale it down smoothly.
        let detail = max(4, Int((pointSize * 4 / 15).rounded(.up)))
        let raster = SpriteRenderer.characterRaster(f, outline: outline, detail: detail)
        guard let box = raster.bounds else { return NSImage(size: NSSize(width: pointSize, height: pointSize)) }
        let artW = CGFloat(box.maxX - box.minX + 1), artH = CGFloat(box.maxY - box.minY + 1)
        let px = pointSize / max(artW, artH)
        return NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let ox = (rect.width - artW * px) / 2 - CGFloat(box.minX) * px
            let oy = (rect.height - artH * px) / 2 - CGFloat(box.minY) * px
            draw(raster, in: ctx, origin: CGPoint(x: ox, y: oy), pixelSize: px, dark: dark, smooth: true)
            return true
        }
    }
}
