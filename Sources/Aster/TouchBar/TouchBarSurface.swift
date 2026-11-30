import AppKit
import AsterAlerts
import AsterAnimation
import AsterAwareness
import AsterCharacter

/// Aster's home in the Touch Bar.
///
/// • Collapsed: a tiny animated Aster sits in the Control Strip, visible over
///   every app. It blinks, wears its glasses in Xcode, snores, and shows a "…"
///   bubble when it has something to say.
/// • Expanded ("the stage"): a full-width bar where Aster walks around, talks,
///   and can be poked, dragged and called over — plus quick buttons.
///
/// The stage folds itself back automatically so you get your Esc key and app
/// controls back.
final class TouchBarSurface: NSObject, NSTouchBarDelegate, StageViewDelegate {
    private enum ID {
        static let tray = NSTouchBarItem.Identifier("dev.aster.tray")
        static let stage = NSTouchBarItem.Identifier("dev.aster.stage")
        static let close = NSTouchBarItem.Identifier("dev.aster.close")
        static let esc = NSTouchBarItem.Identifier("dev.aster.esc")
        static let back = NSTouchBarItem.Identifier("dev.aster.back")
        static let say = NSTouchBarItem.Identifier("dev.aster.say")
        static let remind = NSTouchBarItem.Identifier("dev.aster.remind")
        static let faces = NSTouchBarItem.Identifier("dev.aster.faces")
        static let tricks = NSTouchBarItem.Identifier("dev.aster.tricks")
        static let auto = NSTouchBarItem.Identifier("dev.aster.auto")
        static let notes = NSTouchBarItem.Identifier("dev.aster.notes")
        static let alert = NSTouchBarItem.Identifier("dev.aster.alert")
        static let done = NSTouchBarItem.Identifier("dev.aster.done")
        static let ticker = NSTouchBarItem.Identifier("dev.aster.ticker")
        static let facePrefix = "dev.aster.face."
        static let trickPrefix = "dev.aster.trick."
        static let remindPrefix = "dev.aster.remind."
    }

    private enum Mode { case main, faces, remind, tricks }

    static let stageWidth: CGFloat = 290

    let animator: Animator
    weak var companion: Companion?

    private let stageView: StageView
    private let miniView: MiniCharacterView
    private var trayItem: NSCustomTouchBarItem?
    private var bar: NSTouchBar?
    private var mode = Mode.main
    private(set) var isExpanded = false
    private var autoExpanded = false
    private var lastTouch = Date.distantPast
    private var modeChangedAt = Date.distantPast
    private var popOutDeadline: Date?
    private var autoButton: NSButton?
    private let alertBanner = AlertBannerView(width: 460)
    private let ticker = TickerView(width: 220)
    private var alertKey: String?
    private var alertHoldUntil = Date.distantPast

    var popOutEnabled = true
    var autoCollapseAfter: TimeInterval = 45
    var showEscButton = false {
        didSet { if showEscButton != oldValue { refreshMainLayout() } }
    }
    /// Keep the stage open (alert/phrase always visible). Covers the Esc key,
    /// so the stage gets its own Esc button.
    var pinned = false {
        didSet {
            guard pinned != oldValue else { return }
            refreshMainLayout()
            if pinned { expand(auto: false) }
        }
    }

    init(companion: Companion) {
        self.companion = companion
        let artWidth = Int(Self.stageWidth / TouchBarMetrics.scale)
        animator = Animator(stage: Stage(width: artWidth, height: TouchBarMetrics.artHeight),
                            seed: UInt64(Date().timeIntervalSince1970))
        stageView = StageView(animator: animator, width: Self.stageWidth)
        miniView = MiniCharacterView(animator: animator)
        super.init()
        stageView.delegate = self
        miniView.onTap = { [weak self] in self?.trayTapped() }
        ticker.onTap = { [weak self] in
            self?.touched()
            self?.companion?.alerts?.nextPhrase()
        }
    }

    // MARK: Install

    func install() {
        let item = NSCustomTouchBarItem(identifier: ID.tray)
        item.view = miniView
        item.customizationLabel = "Aster"
        trayItem = item
        TouchBarSupport.setShowsCloseBox(false)
        TouchBarSupport.addSystemTrayItem(item)
        TouchBarSupport.setControlStripPresence(ID.tray, true)
        if pinned { expand(auto: false) }
    }

    func uninstall() {
        if let bar { TouchBarSupport.dismissSystemModal(bar) }
        isExpanded = false
        TouchBarSupport.setControlStripPresence(ID.tray, false)
        if let trayItem { TouchBarSupport.removeSystemTrayItem(trayItem) }
        trayItem = nil
    }

    // MARK: Expand / collapse

    func expand(auto: Bool) {
        popOutDeadline = nil
        if !isExpanded {
            autoExpanded = auto
            setMode(.main)
            let bar = self.bar ?? makeBar()
            self.bar = bar
            TouchBarSupport.presentSystemModal(bar, trayIdentifier: ID.tray)
            isExpanded = true
        } else if !auto {
            autoExpanded = false
        }
        lastTouch = Date()
        miniView.hasMessage = false
    }

    func collapse() {
        guard isExpanded, let bar else { return }
        TouchBarSupport.minimizeSystemModal(bar)
        isExpanded = false
        autoExpanded = false
        setMode(.main)
    }

    func toggle() {
        isExpanded ? collapse() : expand(auto: false)
    }

    private var lastPresenceCheck = Date.distantPast

    /// The Control Strip has a single slot for third-party items; another app
    /// (e.g. a dictation meter) can push Aster out. Politely reclaim it on app
    /// switches, at most every 30 s — never in the middle of something.
    func ensurePresence() {
        guard !isExpanded, Date().timeIntervalSince(lastPresenceCheck) > 30 else { return }
        lastPresenceCheck = Date()
        TouchBarSupport.setControlStripPresence(ID.tray, true)
    }

    /// Debug helper: open the stage on a given page (main, faces, tricks, remind).
    func show(page: String) {
        expand(auto: false)
        switch page {
        case "faces": setMode(.faces)
        case "tricks": setMode(.tricks)
        case "remind": setMode(.remind)
        default: setMode(.main)
        }
    }

    // MARK: Alerts & phrases

    /// Shows (or clears) the active alert. Cheap to call every tick.
    func setAlert(_ inst: AlertInstance?) {
        guard let inst else {
            if alertKey != nil {
                alertKey = nil
                miniView.alertColor = nil
                refreshMainLayout()
            }
            return
        }
        let color = inst.alert.color.flatMap(NSColor.init(hex:)) ?? .systemOrange
        let index = inst.showIndex(at: Date()) ?? 0
        alertBanner.show(label: inst.alert.label, color: color, badge: index > 0 ? "\(index)/\(inst.shows.count - 1)" : nil)
        miniView.alertColor = color
        if alertKey != inst.key {
            alertKey = inst.key
            refreshMainLayout()
        }
    }

    /// An alert is due: pop the stage open for `seconds` (or until Done).
    func presentAlert(for seconds: TimeInterval) {
        expand(auto: true)
        alertHoldUntil = Date().addingTimeInterval(seconds)
    }

    func setPhrase(_ text: String?) {
        ticker.show(text)
    }

    private func refreshMainLayout() {
        if mode == .main { bar?.defaultItemIdentifiers = identifiers(for: .main) }
    }

    /// Aster wants to say something: pop out, but never while you're
    /// typing — wait for a pause (or just show the "…" hint).
    func speechArrived(_ speech: Speech) {
        guard !isExpanded else { return }
        if speech.style == .reply {
            expand(auto: true)
            return
        }
        guard popOutEnabled else {
            miniView.hasMessage = true
            return
        }
        popOutDeadline = Date().addingTimeInterval(15)
        miniView.hasMessage = true
    }

    // MARK: Ticking

    func apply(_ directive: Directive) {
        animator.apply(directive)
        if case .say(let speech) = directive { speechArrived(speech) }
    }

    func tick(dt: Double, idleSeconds: Double) {
        animator.update(dt: dt)
        let now = Date()

        if let deadline = popOutDeadline {
            if animator.speech == nil || now > deadline {
                popOutDeadline = nil
            } else if idleSeconds >= 1.5 {
                expand(auto: true)
            }
        }
        if animator.speech == nil && popOutDeadline == nil { miniView.hasMessage = false }

        if isExpanded {
            // The user (or the system) may have closed it.
            if let bar, !bar.isVisible, now.timeIntervalSince(lastTouch) > 1 {
                isExpanded = false
                autoExpanded = false
            }
            let sinceTouch = now.timeIntervalSince(lastTouch)
            if mode != .main && now.timeIntervalSince(modeChangedAt) > 12 && sinceTouch > 8 { setMode(.main) }
            let holding = pinned || animator.isHeld || now < alertHoldUntil
            if !holding && autoExpanded && animator.speech == nil && sinceTouch > 3 {
                collapse()
            } else if !holding && !autoExpanded && sinceTouch > autoCollapseAfter {
                collapse()
            }
            if isExpanded { stageView.refresh() }
        }
        if !isExpanded { miniView.refresh() }
    }

    func refreshAutoButton() {
        guard let auto = autoButton, let companion else { return }
        auto.image = NSImage(systemSymbolName: companion.settings.autonomous ? "figure.walk" : "figure.stand",
                             accessibilityDescription: "Autonomous")
        auto.bezelColor = companion.settings.autonomous ? nil : NSColor.systemGray
    }

    // MARK: Bar

    private func makeBar() -> NSTouchBar {
        let bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = identifiers(for: .main)
        return bar
    }

    private func setMode(_ newMode: Mode) {
        mode = newMode
        modeChangedAt = Date()
        bar?.defaultItemIdentifiers = identifiers(for: newMode)
    }

    private func identifiers(for mode: Mode) -> [NSTouchBarItem.Identifier] {
        switch mode {
        case .main:
            var ids: [NSTouchBarItem.Identifier] = []
            if showEscButton || pinned { ids.append(ID.esc) }
            if alertKey != nil {
                ids += [ID.close, ID.alert, ID.done, ID.stage]
            } else {
                ids += [ID.close, ID.ticker, ID.stage, ID.say, ID.remind, ID.faces, ID.tricks, ID.auto, ID.notes]
            }
            return ids
        case .faces:
            return [ID.back] + Face.allCases.map { NSTouchBarItem.Identifier(ID.facePrefix + $0.rawValue) }
        case .tricks:
            return [ID.back] + CharacterAction.tricks.map { NSTouchBarItem.Identifier(ID.trickPrefix + $0.rawValue) }
        case .remind:
            return [ID.back] + ["next", "10", "25", "60"].map { NSTouchBarItem.Identifier(ID.remindPrefix + $0) }
        }
    }

    /// Compact fixed-width buttons, so everything fits in the 1004 pt bar.
    private func button(_ identifier: NSTouchBarItem.Identifier, symbol: String? = nil, title: String = "",
                        width: CGFloat = 50, label: String, action: Selector) -> NSCustomTouchBarItem {
        let button: NSButton
        if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) {
            button = NSButton(image: image, target: self, action: action)
        } else {
            button = NSButton(title: title, target: self, action: action)
        }
        button.identifier = NSUserInterfaceItemIdentifier(identifier.rawValue)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        let item = NSCustomTouchBarItem(identifier: identifier)
        item.view = button
        item.customizationLabel = label
        return item
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        switch identifier {
        case ID.stage:
            let item = NSCustomTouchBarItem(identifier: identifier)
            item.view = stageView
            item.visibilityPriority = .high
            return item
        case ID.close: return button(identifier, symbol: "chevron.right.2", label: "Fold", action: #selector(closeTapped))
        case ID.alert:
            let item = NSCustomTouchBarItem(identifier: identifier)
            item.view = alertBanner
            item.visibilityPriority = .high
            return item
        case ID.ticker:
            let item = NSCustomTouchBarItem(identifier: identifier)
            item.view = ticker
            return item
        case ID.done:
            let item = button(identifier, title: "Done ✓", width: 90, label: "Done", action: #selector(doneTapped))
            (item.view as? NSButton)?.bezelColor = .systemGreen
            item.visibilityPriority = .high
            return item
        case ID.esc: return button(identifier, title: "esc", width: 56, label: "Esc", action: #selector(escTapped))
        case ID.back: return button(identifier, symbol: "chevron.backward", label: "Back", action: #selector(backTapped))
        case ID.say: return button(identifier, symbol: "text.bubble", label: "Say something", action: #selector(sayTapped))
        case ID.remind: return button(identifier, symbol: "alarm", label: "Reminders", action: #selector(remindTapped))
        case ID.faces: return button(identifier, symbol: "face.smiling", label: "Faces", action: #selector(facesTapped))
        case ID.tricks: return button(identifier, symbol: "sparkles", label: "Tricks", action: #selector(tricksTapped))
        case ID.notes: return button(identifier, symbol: "note.text", label: "Notes", action: #selector(notesTapped))
        case ID.auto:
            let item = button(identifier, symbol: "figure.walk", label: "Autonomous", action: #selector(autoTapped))
            autoButton = item.view as? NSButton
            refreshAutoButton()
            return item
        default:
            let raw = identifier.rawValue
            if raw.hasPrefix(ID.facePrefix), let face = Face(rawValue: String(raw.dropFirst(ID.facePrefix.count))) {
                return button(identifier, title: face.emoji, width: 46, label: face.displayName, action: #selector(faceTapped(_:)))
            }
            if raw.hasPrefix(ID.trickPrefix),
               let action = CharacterAction(rawValue: String(raw.dropFirst(ID.trickPrefix.count))) {
                return button(identifier, title: action.emoji, width: 56, label: action.displayName, action: #selector(trickTapped(_:)))
            }
            if raw.hasPrefix(ID.remindPrefix) {
                let key = String(raw.dropFirst(ID.remindPrefix.count))
                let title = key == "next" ? "📝 Next reminder" : "⏱ \(key) min"
                return button(identifier, title: title, width: key == "next" ? 150 : 90, label: title,
                              action: #selector(remindOptionTapped(_:)))
            }
            return nil
        }
    }

    // MARK: Actions

    private func touched() { lastTouch = Date() }

    @objc private func closeTapped() { collapse() }
    @objc private func doneTapped() { touched(); companion?.alerts?.done() }
    @objc private func backTapped() { touched(); setMode(.main) }
    @objc private func escTapped() { touched(); companion?.sendEscapeKey() }
    @objc private func sayTapped() { touched(); companion?.interact(.nextSentence) }
    @objc private func remindTapped() { touched(); setMode(.remind) }
    @objc private func facesTapped() { touched(); setMode(.faces) }
    @objc private func tricksTapped() { touched(); setMode(.tricks) }
    @objc private func notesTapped() { touched(); companion?.openNotes() }
    @objc private func autoTapped() {
        touched()
        companion?.toggleAutonomous()
        refreshAutoButton()
    }

    @objc private func faceTapped(_ sender: NSButton) {
        touched()
        let raw = (sender.identifier?.rawValue ?? "").dropFirst(ID.facePrefix.count)
        if let face = Face(rawValue: String(raw)) { companion?.interact(.setFace(face)) }
        setMode(.main)
    }

    @objc private func trickTapped(_ sender: NSButton) {
        touched()
        let raw = (sender.identifier?.rawValue ?? "").dropFirst(ID.trickPrefix.count)
        if let action = CharacterAction(rawValue: String(raw)) { companion?.interact(.perform(action)) }
        setMode(.main)
    }

    @objc private func remindOptionTapped(_ sender: NSButton) {
        touched()
        let key = String((sender.identifier?.rawValue ?? "").dropFirst(ID.remindPrefix.count))
        if key == "next" {
            companion?.interact(.nextReminder)
        } else if let minutes = Double(key) {
            companion?.interact(.remindIn(minutes: minutes, text: nil))
        }
        setMode(.main)
    }

    private func trayTapped() {
        let hadMessage = miniView.hasMessage
        expand(auto: false)
        // If Aster was waiting to tell you something, the bubble is already
        // there — otherwise a tap is a poke.
        if !(hadMessage && animator.speech != nil) { companion?.interact(.poke) }
    }

    // MARK: StageViewDelegate

    func stageDidTouch() {
        touched()
        autoExpanded = false
    }

    func stagePoked() { companion?.interact(.poke) }
    func stagePickedUp() { companion?.interact(.pickUp) }
    func stageDropped(heldSeconds: Double) { companion?.interact(.drop(heldSeconds: heldSeconds)) }
    func stageTapped(fraction: Double) { animator.apply(.walk(to: fraction)) }
}
