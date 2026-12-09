import AppKit
import AsterAnimation
import AsterCharacter
import AsterStorage

/// The desktop companion: a small transparent, non-activating panel. It
/// either stands on top of the Dock (walking along it) or floats wherever you
/// drag it. Used on Macs without a Touch Bar, or alongside it.
///
/// Clicks on empty space fall through to whatever is underneath — only Aster
/// itself and its speech bubble are clickable.
final class FloatingSurface {
    let animator: Animator
    weak var companion: Companion?
    let placement: FloatingPlacement
    var dockPosition: Double = 0.62
    private let panel: FloatingPanel
    private let view: FloatingView
    private(set) var scale: CGFloat
    private var lastAnchorCheck = Date.distantPast

    static let artHeight = 20
    static let bubbleArea: CGFloat = 72

    /// On the Dock, Aster gets a wider stretch to walk along.
    static func artWidth(for placement: FloatingPlacement) -> Int {
        placement == .dock ? 110 : 64
    }

    init(companion: Companion, scale: Int, placement: FloatingPlacement) {
        self.companion = companion
        self.scale = CGFloat(scale)
        self.placement = placement
        let width = Self.artWidth(for: placement)
        animator = Animator(stage: Stage(width: width, height: Self.artHeight),
                            seed: UInt64(Date().timeIntervalSince1970) ^ 0xF10A7)
        view = FloatingView(animator: animator, scale: CGFloat(scale), artWidth: width)
        panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: view.frame.size))
        panel.contentView = view
        view.surface = self
    }

    var isVisible: Bool { panel.isVisible }

    func show(at origin: CGPoint?) {
        if placement == .dock {
            anchorToDock()
        } else if let origin, NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -40, dy: -40).contains(origin) }) {
            panel.setFrameOrigin(origin)
        } else if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            panel.setFrameOrigin(CGPoint(x: vf.maxX - panel.frame.width - 24, y: vf.minY + 12))
        }
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }

    var origin: CGPoint { panel.frame.origin }

    /// Where along the Dock Aster is standing (0…1).
    var dockFraction: Double {
        let line = DockLine.current()
        return Double((panel.frame.midX - line.minX) / max(1, line.maxX - line.minX))
    }

    /// Stand on the Dock's top edge. Re-run when the Dock or screens change.
    func anchorToDock() {
        let line = DockLine.current()
        let width = panel.frame.width
        let center = line.minX + CGFloat(dockPosition) * (line.maxX - line.minX)
        let x = min(max(line.minX, center - width / 2), line.maxX - width)
        // The bottom art row is the shadow: let it rest on the Dock's edge.
        let origin = CGPoint(x: x.rounded(), y: (line.y - scale).rounded())
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    func setAlwaysOnTop(_ onTop: Bool) {
        panel.level = onTop ? .floating : .normal
    }

    func setScale(_ newScale: Int) {
        guard CGFloat(newScale) != scale else { return }
        let oldFrame = panel.frame
        scale = CGFloat(newScale)
        view.setScale(scale)
        let size = view.frame.size
        panel.setFrame(NSRect(x: oldFrame.midX - size.width / 2, y: oldFrame.minY, width: size.width, height: size.height), display: true)
        if placement == .dock { anchorToDock() }
    }

    func apply(_ directive: Directive) {
        animator.apply(directive)
    }

    func tick(dt: Double, watchCursor: Bool, idleSeconds: Double) {
        animator.update(dt: dt)
        guard panel.isVisible else { return }

        // Follow the Dock if it's resized, moved or hidden.
        let now = Date()
        if placement == .dock, !view.isDragging, now.timeIntervalSince(lastAnchorCheck) > 2 {
            lastAnchorCheck = now
            anchorToDock()
        }

        // Eyes follow the mouse cursor.
        let mouse = NSEvent.mouseLocation
        let charRect = view.characterScreenRect()
        if watchCursor && idleSeconds < 4 {
            let dx = mouse.x - charRect.midX, dy = mouse.y - charRect.midY
            animator.gazeTarget = (abs(dx) < 40 ? 0 : (dx > 0 ? 1 : -1), abs(dy) < 40 ? 0 : (dy > 0 ? -1 : 1))
        } else {
            animator.gazeTarget = nil
        }

        // Click-through except on Aster and the bubble.
        if !view.isDragging {
            let hot = view.hotScreenRects().contains { $0.insetBy(dx: -4, dy: -4).contains(mouse) }
            if panel.ignoresMouseEvents == hot { panel.ignoresMouseEvents = !hot }
        }
        view.refresh()
    }

    // Called by the view.
    func poked() { companion?.interact(.poke) }
    func bubbleClicked() { companion?.floatingBubbleClicked() }
    func pickedUp() { companion?.interact(.pickUp) }
    func dropped(held: Double) {
        companion?.interact(.drop(heldSeconds: held))
        companion?.floatingMoved(self)
    }
    func menu() -> NSMenu? { companion?.makeMenu() }
    func move(by delta: CGPoint) {
        // On the Dock, Aster only slides sideways.
        let dy = placement == .dock ? 0 : delta.y
        panel.setFrameOrigin(CGPoint(x: panel.frame.origin.x + delta.x, y: panel.frame.origin.y + dy))
    }
}

/// The line Aster stands on in Dock mode: the top edge of a bottom Dock, or
/// the bottom of the screen if the Dock is hidden or on the side. Read from
/// the screen's reserved area — no permissions needed.
enum DockLine {
    struct Line {
        var y: CGFloat
        var minX: CGFloat
        var maxX: CGFloat
    }

    static func current() -> Line {
        let screens = NSScreen.screens
        let docked = screens.first { $0.visibleFrame.minY > $0.frame.minY + 1 }
        guard let screen = docked ?? screens.first else { return Line(y: 0, minX: 0, maxX: 800) }
        let orientation = CFPreferencesCopyAppValue("orientation" as CFString, "com.apple.dock" as CFString) as? String ?? "bottom"
        let y = orientation == "bottom" ? screen.visibleFrame.minY : screen.frame.minY
        return Line(y: y, minX: screen.frame.minX, maxX: screen.frame.maxX)
    }
}

final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FloatingView: NSView {
    let animator: Animator
    weak var surface: FloatingSurface?
    private var scale: CGFloat
    private let artWidth: Int
    private var lastFrame: CharacterFrame?
    private var lastBubble: String?
    private var mouseDownAt: CGPoint?
    private var grabbed = false
    private(set) var isDragging = false

    init(animator: Animator, scale: CGFloat, artWidth: Int) {
        self.animator = animator
        self.scale = scale
        self.artWidth = artWidth
        super.init(frame: .zero)
        setScale(scale)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func setScale(_ s: CGFloat) {
        scale = s
        setFrameSize(NSSize(width: CGFloat(artWidth) * s,
                            height: FloatingSurface.bubbleArea + CGFloat(FloatingSurface.artHeight) * s))
        lastFrame = nil
        needsDisplay = true
    }

    private var stageOrigin: CGPoint { CGPoint(x: 0, y: FloatingSurface.bubbleArea) }

    func refresh() {
        let f = animator.frame()
        let bubble = animator.speech.map { SpeechLayout.prefix(for: $0.style) + $0.text }
        if f != lastFrame || bubble != lastBubble {
            lastFrame = f
            lastBubble = bubble
            needsDisplay = true
        }
    }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Aster's body in view coordinates.
    private func characterRect() -> CGRect {
        let f = lastFrame ?? animator.frame()
        let top = CGFloat(animator.stage.groundTop - f.lift - 3)
        return CGRect(x: stageOrigin.x + CGFloat(f.x) * scale, y: stageOrigin.y + top * scale,
                      width: 15 * scale, height: CGFloat(18 + f.lift) * scale)
    }

    private var bubbleRect: CGRect = .zero

    func characterScreenRect() -> CGRect { screenRect(characterRect()) }

    func hotScreenRects() -> [CGRect] {
        var rects = [characterScreenRect()]
        if lastBubble != nil && !bubbleRect.isEmpty { rects.append(screenRect(bubbleRect)) }
        return rects
    }

    private func screenRect(_ r: CGRect) -> CGRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(r, to: nil))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let f = lastFrame ?? animator.frame()
        PixelPainter.drawScene(f, groundTop: animator.stage.groundTop, outline: true, in: ctx, origin: stageOrigin,
                               unitScale: scale, dark: isDark)

        bubbleRect = .zero
        guard let text = lastBubble else { return }
        let dark = isDark
        let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let textColor: NSColor = dark ? .white : NSColor(white: 0.1, alpha: 1)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let maxText = bounds.width - 28
        let bound = (text as NSString).boundingRect(with: NSSize(width: maxText, height: 200),
                                                    options: [.usesLineFragmentOrigin], attributes: attrs)
        let w = ceil(bound.width) + 20
        let h = min(FloatingSurface.bubbleArea - 10, ceil(bound.height) + 12)
        let charRect = characterRect()
        var x = charRect.midX - w / 2
        x = min(max(4, x), bounds.width - w - 4)
        let y = max(2, charRect.minY - h - 6)
        let rect = CGRect(x: x, y: y, width: w, height: h)
        bubbleRect = rect

        ctx.saveGState()
        let path = CGMutablePath()
        path.addRoundedRect(in: rect, cornerWidth: 10, cornerHeight: 10)
        let tipX = min(max(rect.minX + 12, charRect.midX), rect.maxX - 12)
        path.move(to: CGPoint(x: tipX - 6, y: rect.maxY - 0.5))
        path.addLine(to: CGPoint(x: tipX, y: rect.maxY + 6))
        path.addLine(to: CGPoint(x: tipX + 6, y: rect.maxY - 0.5))
        path.closeSubpath()
        let fill = dark ? NSColor(srgbRed: 0.17, green: 0.17, blue: 0.18, alpha: 0.96) : NSColor(white: 1, alpha: 0.97)
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 6, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if animator.speech?.style == .reminder {
            ctx.setStrokeColor(PixelPainter.color(.body, dark: dark))
            ctx.setLineWidth(1.5)
            ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: 0.75, dy: 0.75), cornerWidth: 10, cornerHeight: 10, transform: nil))
            ctx.strokePath()
        }
        ctx.restoreGState()
        (text as NSString).draw(with: rect.insetBy(dx: 10, dy: 6), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: attrs)
    }

    // MARK: Mouse

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownAt = NSEvent.mouseLocation
        grabbed = false
        isDragging = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownAt else { return }
        let now = NSEvent.mouseLocation
        if !grabbed && hypot(now.x - start.x, now.y - start.y) > 3 {
            grabbed = true
            animator.grab(atStageX: Double(characterRect().midX / scale))
            surface?.pickedUp()
        }
        if grabbed {
            surface?.move(by: CGPoint(x: now.x - start.x, y: now.y - start.y))
            mouseDownAt = now
        }
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        if grabbed {
            grabbed = false
            surface?.dropped(held: animator.release())
        } else if characterRect().insetBy(dx: -4, dy: -4).contains(convert(event.locationInWindow, from: nil)) {
            surface?.poked()
        } else if bubbleRect.contains(convert(event.locationInWindow, from: nil)) {
            surface?.bubbleClicked()
        }
        mouseDownAt = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = surface?.menu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}
