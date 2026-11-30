import AppKit
import AsterAnimation
import AsterCharacter

protocol StageViewDelegate: AnyObject {
    func stageDidTouch()
    func stagePoked()
    func stagePickedUp()
    func stageDropped(heldSeconds: Double)
    func stageTapped(fraction: Double)
}

/// Art pixels are 1.5 pt = 3 device pixels on the Touch Bar's 2× panel, which
/// keeps them perfectly crisp and leaves 5 rows of headroom for hops.
enum TouchBarMetrics {
    static let scale: CGFloat = 1.5
    static let height: CGFloat = 30
    static let artHeight = 20
}

/// The wide Touch Bar stage: Aster walks, naps and talks here.
final class StageView: NSView {
    let animator: Animator
    weak var delegate: StageViewDelegate?
    private let width: CGFloat
    private var lastFrame: CharacterFrame?
    private var lastBubble: String?
    private var touchStart: (x: CGFloat, onCharacter: Bool)?
    private var grabbed = false

    init(animator: Animator, width: CGFloat) {
        self.animator = animator
        self.width = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: TouchBarMetrics.height))
        allowedTouchTypes = [.direct]
        wantsRestingTouches = false
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: TouchBarMetrics.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: width, height: TouchBarMetrics.height) }

    /// Redraws only if something visible changed.
    func refresh() {
        let f = animator.frame()
        let bubble = currentBubbleText()
        if f != lastFrame || bubble != lastBubble {
            lastFrame = f
            lastBubble = bubble
            needsDisplay = true
        }
    }

    private func currentBubbleText() -> String? {
        guard let speech = animator.speech else { return nil }
        let pages = SpeechLayout.pages(for: speech, maxWidth: bubbleMaxWidth(for: lastFrame), font: SpeechLayout.touchBarFont)
        let elapsed = animator.time - animator.speechStarted
        let per = max(2.2, speech.duration / Double(pages.count))
        return pages[min(pages.count - 1, Int(elapsed / per))]
    }

    private func bubbleMaxWidth(for f: CharacterFrame?) -> CGFloat {
        let s = TouchBarMetrics.scale
        let left = CGFloat(f?.x ?? 0) * s
        let right = width - left - 15 * s
        return min(560, max(left, right) - 14)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let f = lastFrame ?? animator.frame()
        let pixels = SpriteRenderer.scene(f, groundTop: animator.stage.groundTop, outline: false)
        PixelPainter.draw(pixels, in: ctx, origin: .zero, scale: TouchBarMetrics.scale, dark: true)

        if let text = lastBubble, let speech = animator.speech {
            let s = TouchBarMetrics.scale
            let charLeft = CGFloat(f.x) * s
            let charRight = charLeft + 15 * s
            let onRight = (width - charRight) >= charLeft
            SpeechLayout.drawTouchBarBubble(text: text, style: speech.style, in: ctx,
                                            anchorX: onRight ? charRight + 2 : charLeft - 2,
                                            pointsRight: !onRight, maxWidth: bubbleMaxWidth(for: f))
        }
    }

    // MARK: Touches (Touch Bar delivers .direct touches)

    private func artX(_ touch: NSTouch) -> (CGFloat, Double, Double) {
        let p = touch.location(in: self)
        return (p.x, Double(p.x / TouchBarMetrics.scale), Double(p.y / TouchBarMetrics.scale))
    }

    override func touchesBegan(with event: NSEvent) {
        guard let touch = event.touches(matching: .began, in: self).first else { return }
        delegate?.stageDidTouch()
        let (px, ax, ay) = artX(touch)
        touchStart = (px, animator.hitTest(stageX: ax, stageY: ay))
        grabbed = false
    }

    override func touchesMoved(with event: NSEvent) {
        guard let start = touchStart, start.onCharacter,
              let touch = event.touches(matching: .moved, in: self).first else { return }
        let (px, ax, _) = artX(touch)
        if !grabbed && abs(px - start.x) > 5 {
            grabbed = true
            animator.grab(atStageX: ax)
            delegate?.stagePickedUp()
        }
        if grabbed { animator.drag(toStageX: ax) }
        delegate?.stageDidTouch()
    }

    override func touchesEnded(with event: NSEvent) {
        guard let start = touchStart else { return }
        touchStart = nil
        if grabbed {
            grabbed = false
            delegate?.stageDropped(heldSeconds: animator.release())
        } else if start.onCharacter {
            delegate?.stagePoked()
        } else {
            let fraction = Double((start.x - 15 * TouchBarMetrics.scale / 2) / max(1, width - 15 * TouchBarMetrics.scale))
            delegate?.stageTapped(fraction: min(1, max(0, fraction)))
        }
    }

    override func touchesCancelled(with event: NSEvent) {
        if grabbed { delegate?.stageDropped(heldSeconds: animator.release()) }
        grabbed = false
        touchStart = nil
    }
}

/// The little Aster that lives permanently in the Control Strip.
final class MiniCharacterView: NSView {
    let animator: Animator
    var onTap: (() -> Void)?
    /// Show a "…" bubble: Aster has something to say (tap to read).
    var hasMessage = false {
        didSet { if hasMessage != oldValue { needsDisplay = true } }
    }
    /// A dot in the alert's color while an alert is waiting for Done.
    var alertColor: NSColor? {
        didSet { if alertColor != oldValue { needsDisplay = true } }
    }
    private static let artWidth = 24
    private var lastFrame: CharacterFrame?

    init(animator: Animator) {
        self.animator = animator
        let w = CGFloat(Self.artWidth) * TouchBarMetrics.scale
        super.init(frame: NSRect(x: 0, y: 0, width: w, height: TouchBarMetrics.height))
        allowedTouchTypes = [.direct]
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: w).isActive = true
        heightAnchor.constraint(equalToConstant: TouchBarMetrics.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func centeredFrame() -> CharacterFrame {
        var f = animator.frame()
        let target = (Self.artWidth - SpriteRenderer.size) / 2
        let dx = target - f.x
        f.x = target
        f.particles = f.particles.compactMap { p in
            var q = p
            q.x += dx
            return (q.x > -4 && q.x < Self.artWidth + 2) ? q : nil
        }
        return f
    }

    func refresh() {
        let f = centeredFrame()
        if f != lastFrame {
            lastFrame = f
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let f = lastFrame ?? centeredFrame()
        var pixels = SpriteRenderer.scene(f, groundTop: TouchBarMetrics.artHeight - SpriteRenderer.size, outline: false)
        if hasMessage {
            let hint = ParticleSprite(x: Self.artWidth - 5, y: 0, glyph: .speechHint, ink: .shine)
            for (cx, cy) in hint.glyph.cells { pixels.append(ArtPixel(hint.x + cx, hint.y + cy, .shine)) }
        }
        PixelPainter.draw(pixels, in: ctx, origin: .zero, scale: TouchBarMetrics.scale, dark: true)
        if let alertColor {
            ctx.setFillColor(alertColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: bounds.maxX - 8, y: 2, width: 7, height: 7))
        }
    }

    override func touchesBegan(with event: NSEvent) {}

    override func touchesEnded(with event: NSEvent) {
        onTap?()
    }

    override func mouseUp(with event: NSEvent) {
        onTap?()
    }
}

/// Text layout & drawing for speech bubbles.
enum SpeechLayout {
    static let touchBarFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    static func prefix(for style: SpeechStyle) -> String {
        style == .reminder ? "📝 " : ""
    }

    private static var pageCache: [String: [String]] = [:]

    /// Greedy word-wrap into single-line pages that fit `maxWidth`.
    static func pages(for speech: Speech, maxWidth: CGFloat, font: NSFont) -> [String] {
        let text = prefix(for: speech.style) + speech.text
        let key = "\(Int(maxWidth))|\(text)"
        if let cached = pageCache[key] { return cached }
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        func fits(_ s: String) -> Bool { (s as NSString).size(withAttributes: attrs).width + 20 <= maxWidth }
        var pages: [String] = []
        var current = ""
        for word in text.split(separator: " ") {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if fits(candidate) || current.isEmpty {
                current = candidate
            } else {
                pages.append(current + " …")
                current = String(word)
            }
        }
        if !current.isEmpty { pages.append(current) }
        if pages.isEmpty { pages = [text] }
        if pageCache.count > 200 { pageCache.removeAll() }
        pageCache[key] = pages
        return pages
    }

    static func drawTouchBarBubble(text: String, style: SpeechStyle, in ctx: CGContext, anchorX: CGFloat,
                                   pointsRight: Bool, maxWidth: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: touchBarFont, .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        let w = min(maxWidth, size.width + 20)
        let h: CGFloat = 24
        let tail: CGFloat = 5
        let x = pointsRight ? anchorX - tail - w : anchorX + tail
        let rect = CGRect(x: x, y: 3, width: w, height: h)

        ctx.saveGState()
        ctx.setShouldAntialias(true)
        let fill: NSColor = style == .reminder
            ? NSColor(srgbRed: 0.42, green: 0.22, blue: 0.15, alpha: 1)
            : NSColor(srgbRed: 0.23, green: 0.23, blue: 0.24, alpha: 1)
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.fillPath()
        // Tail pointing at Aster.
        ctx.beginPath()
        let midY = rect.midY + 2
        if pointsRight {
            ctx.move(to: CGPoint(x: rect.maxX - 1, y: midY - 4))
            ctx.addLine(to: CGPoint(x: anchorX, y: midY + 1))
            ctx.addLine(to: CGPoint(x: rect.maxX - 1, y: midY + 4))
        } else {
            ctx.move(to: CGPoint(x: rect.minX + 1, y: midY - 4))
            ctx.addLine(to: CGPoint(x: anchorX, y: midY + 1))
            ctx.addLine(to: CGPoint(x: rect.minX + 1, y: midY + 4))
        }
        ctx.closePath()
        ctx.fillPath()
        if style == .reminder {
            ctx.setStrokeColor(PixelPainter.color(.body, dark: true))
            ctx.setLineWidth(1)
            ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 8, cornerHeight: 8, transform: nil))
            ctx.strokePath()
        }
        ctx.restoreGState()

        let textRect = CGRect(x: rect.minX + 10, y: rect.minY + (h - size.height) / 2, width: w - 20, height: size.height)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        var a = attrs
        a[.paragraphStyle] = para
        (text as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a)
    }
}
