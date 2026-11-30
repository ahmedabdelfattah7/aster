import AppKit

/// The active alert on the Touch Bar: a colored pill with the label.
final class AlertBannerView: NSView {
    private(set) var label = ""
    private(set) var color = NSColor.systemOrange
    private(set) var badge: String?
    private let width: CGFloat

    init(width: CGFloat) {
        self.width = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: TouchBarMetrics.height))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: TouchBarMetrics.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(label: String, color: NSColor, badge: String?) {
        guard label != self.label || color != self.color || badge != self.badge else { return }
        self.label = label
        self.color = color
        self.badge = badge
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = bounds.insetBy(dx: 1, dy: 2)
        color.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
        let ink: NSColor = color.prefersDarkText ? .black : .white
        var textRect = pill.insetBy(dx: 12, dy: 0)
        if let badge {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                                                        .foregroundColor: ink.withAlphaComponent(0.75)]
            let size = (badge as NSString).size(withAttributes: attrs)
            (badge as NSString).draw(at: CGPoint(x: pill.minX + 10, y: pill.midY - size.height / 2), withAttributes: attrs)
            textRect.origin.x += size.width + 8
            textRect.size.width -= (size.width + 8) * 2
        }
        SpeechText.drawCentered(label, in: textRect, font: .systemFont(ofSize: 14, weight: .semibold), color: ink)
    }
}

/// Rotating encouraging phrase, shown between alerts. Tap for the next one.
final class TickerView: NSView {
    var onTap: (() -> Void)?
    private(set) var text = ""
    private let width: CGFloat

    init(width: CGFloat) {
        self.width = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: TouchBarMetrics.height))
        allowedTouchTypes = [.direct]
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: TouchBarMetrics.height).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ newText: String?) {
        let value = newText ?? ""
        guard value != text else { return }
        text = value
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        SpeechText.drawCentered(text, in: bounds.insetBy(dx: 6, dy: 0),
                                font: .systemFont(ofSize: 13, weight: .medium), color: NSColor(white: 0.82, alpha: 1))
    }

    override func touchesEnded(with event: NSEvent) { onTap?() }
}

enum SpeechText {
    /// One line, vertically centered, truncated with "…" (handles Arabic RTL).
    static func drawCentered(_ text: String, in rect: NSRect, font: NSFont, color: NSColor) {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        let height = ceil(font.ascender - font.descender + font.leading)
        (text as NSString).draw(in: NSRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height),
                                withAttributes: attrs)
    }
}

extension NSColor {
    /// "#RRGGBB" → color.
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// Light backgrounds get dark text.
    var prefersDarkText: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent > 0.6
    }
}
