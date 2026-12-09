import AppKit
import AsterAnimation
import AsterCharacter

/// Offscreen renders for docs, visual checks and the app icon:
///   Aster --render-gallery out.png
///   Aster --render-iconset Aster.iconset
///   Aster --snapshot-touchbar out.png
///   Aster --render-demo demo.gif
enum Gallery {
    static func run(_ options: LaunchOptions) {
        if let path = options.renderGallery { renderGallery(to: path) }
        if let dir = options.renderIconset { renderIconset(to: dir) }
        if let path = options.snapshotTouchBar { snapshotTouchBar(to: path) }
        if let path = options.renderDemo { renderDemoGIF(to: path) }
    }

    // MARK: Helpers

    /// Draws into an offscreen bitmap with a flipped (y-down) context.
    private static func bitmap(size: NSSize, scale: CGFloat, background: NSColor?, _ draw: (CGContext) -> Void) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let base = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = size
        let cg = base.cgContext
        cg.translateBy(x: 0, y: size.height * scale)
        cg.scaleBy(x: scale, y: -scale)
        let flipped = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = flipped
        if let background {
            cg.setFillColor(background.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))
        }
        draw(cg)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func png(size: NSSize, scale: CGFloat = 2, to path: String, background: NSColor?, _ draw: (CGContext) -> Void) {
        if let data = bitmap(size: size, scale: scale, background: background, draw)?.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }

    // MARK: Animated demo (README)

    /// A short Touch Bar "movie" made with the real StageView and Animator:
    /// hello → walk → Xcode glasses → nervous tests → celebration → nap.
    static func renderDemoGIF(to path: String) {
        let stageWidth: CGFloat = 560
        let animator = Animator(stage: Stage(width: Int(stageWidth / TouchBarMetrics.scale), height: TouchBarMetrics.artHeight), seed: 21)
        let stage = StageView(animator: animator, width: stageWidth)
        stage.frame = NSRect(x: 0, y: 0, width: stageWidth, height: TouchBarMetrics.height)

        let fps = 10.0
        let script: [(Double, [Directive])] = [
            (0.2, [.perform(.wave), .say(Speech("Yo. I live in your Touch Bar now.", duration: 2.6))]),
            (3.0, [.walk(to: 0.14)]),
            (5.2, [.wear(.glasses), .wear(.laptop), .mood(.working), .perform(.nod),
                   .say(Speech("Xcode. Glasses on.", duration: 3))]),
            (8.6, [.remove(.hands), .mood(.nervous), .burst(.sweat), .say(Speech("Tests running. Not nervous. You're nervous.", duration: 2.6))]),
            (11.6, [.mood(.happy), .perform(.celebrate), .say(Speech("All green. Too easy.", style: .reaction, duration: 2.6))]),
            (14.6, [.remove(.eyes), .perform(.yawn)]),
            (16.4, [.sleep]),
        ]
        // Drop in from above on the left.
        animator.apply(.mood(.happy))
        animator.grab(atStageX: 30)
        animator.release()
        let total = 19.5
        var cursor = 0
        var frames: [CGImage] = []
        var t = 0.0
        while t < total {
            while cursor < script.count && script[cursor].0 <= t {
                animator.apply(script[cursor].1)
                cursor += 1
            }
            animator.update(dt: 1 / fps)
            stage.refresh()
            let size = NSSize(width: stageWidth + 24, height: 34)
            let rep = bitmap(size: size, scale: 2, background: nil) { ctx in
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: 7, cornerHeight: 7, transform: nil))
                ctx.fillPath()
                ctx.translateBy(x: 12, y: 2)
                stage.draw(stage.bounds)
            }
            if let image = rep?.cgImage { frames.append(image) }
            t += 1 / fps
        }

        let url = URL(fileURLWithPath: path) as CFURL
        guard let dest = CGImageDestinationCreateWithURL(url, "com.compuserve.gif" as CFString, frames.count, nil) else { return }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        for frame in frames { CGImageDestinationAddImage(dest, frame, props) }
        if CGImageDestinationFinalize(dest) { print("wrote \(path) (\(frames.count) frames)") }
    }

    private static func label(_ text: String, at point: CGPoint, color: NSColor = .white, size: CGFloat = 11) {
        (text as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium),
                                                            .foregroundColor: color])
    }

    private static func frame(face: Face, outfit: Outfit = Outfit(), action: CharacterAction? = nil, at t: Double = 0) -> CharacterFrame {
        let a = Animator(stage: Stage(width: 15, height: 18), seed: 3)
        a.apply(.mood(face))
        for item in [outfit.eyes, outfit.head, outfit.hands].compactMap({ $0 }) { a.apply(.wear(item)) }
        a.update(dt: 0.05)
        if let action {
            a.apply(.perform(action))
            var remaining = t
            while remaining > 0 { a.update(dt: min(0.05, remaining)); remaining -= 0.05 }
        }
        var f = a.frame()
        f.x = 0
        f.particles = []
        f.tremble = 0
        if action == nil && face != .sleeping && face != .laughing { f.bodyDrop = 0 }
        if action == nil { f.eyes = face == .sleeping ? .closed : f.eyes }
        return f
    }

    private static func cell(_ f: CharacterFrame, in ctx: CGContext, at origin: CGPoint, scale: CGFloat, dark: Bool, outline: Bool) {
        PixelPainter.drawScene(f, groundTop: 3, outline: outline, in: ctx, origin: origin, unitScale: scale, dark: dark)
    }

    // MARK: Gallery

    static func renderGallery(to path: String) {
        let scale: CGFloat = 6
        let cellW: CGFloat = 132, cellH: CGFloat = 150
        let cols = 8
        let faces = Face.allCases
        let accessories: [(String, Outfit)] = [
            ("glasses", Outfit(eyes: .glasses)), ("shades", Outfit(eyes: .shades)),
            ("headphones", Outfit(head: .headphones)), ("party hat", Outfit(head: .partyHat)),
            ("nightcap", Outfit(head: .nightcap)), ("coffee", Outfit(hands: .coffee)),
            ("laptop", Outfit(eyes: .glasses, hands: .laptop)), ("all set", Outfit(eyes: .glasses, head: .headphones, hands: .coffee)),
        ]
        let actions: [(CharacterAction, Double)] = [
            (.celebrate, 1.4), (.sideEye, 1.0), (.phone, 1.0), (.facepalm, 0.8), (.yawn, 0.9), (.wave, 0.7), (.faint, 1.4), (.dance, 0.7),
        ]
        let faceRows = (faces.count + cols - 1) / cols
        let rows = faceRows + 1 + 1 + 1
        let size = NSSize(width: CGFloat(cols) * cellW + 40, height: CGFloat(rows) * cellH + 100)
        png(size: size, scale: 1, to: path, background: NSColor(white: 0.08, alpha: 1)) { ctx in
            label("Aster — faces, outfits and moves", at: CGPoint(x: 20, y: 18), size: 18)
            for (i, face) in faces.enumerated() {
                let x = 20 + CGFloat(i % cols) * cellW, y = 60 + CGFloat(i / cols) * cellH
                cell(frame(face: face), in: ctx, at: CGPoint(x: x + 20, y: y), scale: scale, dark: true, outline: false)
                label("\(face.emoji) \(face.displayName)", at: CGPoint(x: x + 20, y: y + 118))
            }
            for (i, (name, outfit)) in accessories.enumerated() {
                let x = 20 + CGFloat(i) * cellW, y = 60 + CGFloat(faceRows) * cellH
                cell(frame(face: name == "laptop" ? .working : .happy, outfit: outfit), in: ctx, at: CGPoint(x: x + 20, y: y),
                     scale: scale, dark: true, outline: false)
                label(name, at: CGPoint(x: x + 20, y: y + 118))
            }
            for (i, (action, t)) in actions.enumerated() {
                let x = 20 + CGFloat(i) * cellW, y = 60 + CGFloat(faceRows + 1) * cellH
                cell(frame(face: .happy, action: action, at: t), in: ctx, at: CGPoint(x: x + 20, y: y), scale: scale, dark: true, outline: false)
                label(action.displayName, at: CGPoint(x: x + 20, y: y + 118))
            }
            // Reactions: Antigravity, music, Claude.
            func live(_ setup: (Animator) -> Void, seconds: Double) -> CharacterFrame {
                let a = Animator(stage: Stage(width: 15, height: 18), seed: 5)
                setup(a)
                var t = 0.0
                while t < seconds { a.update(dt: 0.04); t += 0.04 }
                var f = a.frame()
                f.x = 0
                f.particles = []
                return f
            }
            let extras: [(String, CharacterFrame)] = [
                ("levitate (rising)", live({ $0.apply(.perform(.levitate)) }, seconds: 0.4)),
                ("levitate", live({ $0.apply(.perform(.levitate)) }, seconds: 1.7)),
                ("groove ♪", live({ $0.apply(.wear(.headphones)); $0.apply(.groove(true)) }, seconds: 0.1)),
                ("groove ♪ (bob)", live({ $0.apply(.wear(.headphones)); $0.apply(.groove(true)) }, seconds: 0.4)),
                ("coding + music", live({
                    $0.apply(.mood(.working)); $0.apply(.wear(.glasses)); $0.apply(.wear(.headphones)); $0.apply(.wear(.laptop))
                }, seconds: 0.5)),
                ("Claude opened", live({ $0.apply(.mood(.love)) }, seconds: 0.5)),
                ("shades drop", live({ $0.apply(.perform(.celebrate)) }, seconds: 0.4)),
                ("sleepy", live({ $0.apply(.mood(.sleepy)); $0.apply(.wear(.laptop)) }, seconds: 0.5)),
            ]
            for (i, (name, f)) in extras.enumerated() {
                let x = 20 + CGFloat(i) * cellW, y = 60 + CGFloat(faceRows + 2) * cellH
                cell(f, in: ctx, at: CGPoint(x: x + 20, y: y), scale: scale, dark: true, outline: false)
                label(name, at: CGPoint(x: x + 20, y: y + 118))
            }
        }
        // Light-mode floating look, with outline.
        let lightPath = (path as NSString).deletingPathExtension + "-light.png"
        png(size: NSSize(width: 4 * cellW + 40, height: cellH + 40), scale: 1, to: lightPath, background: NSColor(white: 0.95, alpha: 1)) { ctx in
            for (i, face) in [Face.happy, .thinking, .love, .working].enumerated() {
                cell(frame(face: face, outfit: face == .working ? Outfit(eyes: .glasses) : Outfit()), in: ctx,
                     at: CGPoint(x: 40 + CGFloat(i) * cellW, y: 20), scale: scale, dark: false, outline: true)
            }
        }
    }

    // MARK: App icon

    static func renderIconset(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for mult in [1, 2] {
                let px = base * mult
                let name = mult == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                let size = NSSize(width: px, height: px)
                png(size: size, scale: 1, to: (dir as NSString).appendingPathComponent(name), background: nil) { ctx in
                    let inset = CGFloat(px) * 0.09
                    let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
                    let radius = rect.width * 0.225
                    ctx.saveGState()
                    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                    ctx.clip()
                    let colors = [NSColor(srgbRed: 0.16, green: 0.12, blue: 0.11, alpha: 1).cgColor,
                                  NSColor(srgbRed: 0.07, green: 0.06, blue: 0.06, alpha: 1).cgColor] as CFArray
                    if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
                    }
                    ctx.restoreGState()
                    var f = frame(face: .happy)
                    f.shadow = false
                    // Drawn finer than the icon and scaled down smoothly, so it
                    // stays clean at every size from 16 px to 1024 px.
                    let scale = rect.width * 0.72 / 16
                    let detail = max(8, Int((scale * 2).rounded(.up)))
                    let raster = SpriteRenderer.characterRaster(f, outline: false, detail: detail)
                    PixelPainter.draw(raster, in: ctx, origin: CGPoint(x: rect.midX - 7.5 * scale, y: rect.midY - 7 * scale),
                                      pixelSize: scale / CGFloat(detail), dark: true, smooth: true)
                }
            }
        }
    }

    // MARK: Touch Bar snapshot (uses the real Touch Bar views)

    static func snapshotTouchBar(to path: String) {
        let animator = Animator(stage: Stage(width: Int(TouchBarSurface.stageWidth / TouchBarMetrics.scale),
                                             height: TouchBarMetrics.artHeight), seed: 11)
        animator.apply(.mood(.working))
        animator.apply(.wear(.glasses))
        animator.apply(.walk(to: 0.12))
        for _ in 0..<200 { animator.update(dt: 0.05) }
        animator.apply(.say(Speech("Xcode. Glasses on.", style: .reaction, duration: 10)))
        animator.update(dt: 0.05)
        let stage = StageView(animator: animator, width: TouchBarSurface.stageWidth)
        stage.frame = NSRect(x: 0, y: 0, width: TouchBarSurface.stageWidth, height: 30)
        stage.refresh()

        let sleepy = Animator(stage: Stage(width: 24, height: 20), seed: 5)
        sleepy.apply(.sleep)
        for _ in 0..<60 { sleepy.update(dt: 0.05) }
        let mini = MiniCharacterView(animator: sleepy)
        mini.frame = NSRect(x: 0, y: 0, width: 36, height: 30)
        mini.refresh()

        let total = NSSize(width: 1085, height: 30)
        png(size: total, scale: 2, to: path, background: .black) { ctx in
            for (view, x) in [(stage as NSView, CGFloat(60)), (mini as NSView, CGFloat(760))] {
                ctx.saveGState()
                ctx.translateBy(x: x, y: 0)
                view.draw(view.bounds)
                ctx.restoreGState()
            }
            label("← Control Strip (collapsed, napping)", at: CGPoint(x: 805, y: 8), color: .gray)
        }
    }
}
