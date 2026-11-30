import AppKit
import AsterAnimation
import AsterCharacter

/// Draws art pixels into a Core Graphics context. Pixels are grouped by color
/// and filled in one call per color, with antialiasing off for crisp edges.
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

    /// `ctx` must be in a flipped (y-down) coordinate system.
    static func draw(_ pixels: [ArtPixel], in ctx: CGContext, origin: CGPoint, scale: CGFloat, dark: Bool) {
        ctx.saveGState()
        ctx.setShouldAntialias(false)
        var groups: [Ink: [CGRect]] = [:]
        var order: [Ink] = []
        for p in pixels {
            if groups[p.ink] == nil { order.append(p.ink) }
            groups[p.ink, default: []].append(CGRect(x: origin.x + CGFloat(p.x) * scale,
                                                     y: origin.y + CGFloat(p.y) * scale,
                                                     width: scale, height: scale))
        }
        // Outline and shadow first so they sit underneath.
        let ordered = order.sorted { rank($0) < rank($1) }
        for ink in ordered {
            ctx.setFillColor(color(ink, dark: dark))
            ctx.fill(groups[ink] ?? [])
        }
        ctx.restoreGState()
    }

    private static func rank(_ ink: Ink) -> Int {
        switch ink {
        case .shadow: 0
        case .outline: 1
        default: 2
        }
    }

    /// A small image of Aster's face — used for the menu bar and app icon.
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
        let pixels = SpriteRenderer.characterPixels(f, outline: outline)
        let minX = pixels.map(\.x).min() ?? 0, maxX = pixels.map(\.x).max() ?? 14
        let minY = pixels.map(\.y).min() ?? 0, maxY = pixels.map(\.y).max() ?? 14
        let artW = CGFloat(maxX - minX + 1), artH = CGFloat(maxY - minY + 1)
        let scale = floor(pointSize / max(artW, artH) * 2) / 2
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let ox = ((rect.width - artW * scale) / 2).rounded() - CGFloat(minX) * scale
            let oy = ((rect.height - artH * scale) / 2).rounded() - CGFloat(minY) * scale
            draw(pixels, in: ctx, origin: CGPoint(x: ox, y: oy), scale: scale, dark: dark)
            return true
        }
        return image
    }
}
