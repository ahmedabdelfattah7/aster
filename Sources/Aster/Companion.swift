import AppKit
import AsterAlerts
import AsterAnimation
import AsterAwareness
import AsterBehavior
import AsterCharacter
import AsterStorage
import Combine
import os

/// The coordinator. Wires awareness → brain → bodies, and exposes the user
/// actions used by the Touch Bar, floating companion, menu, hotkeys and URLs.
final class Companion {
    let options: LaunchOptions
    let settingsStore: SettingsStore
    let notesStore: NotesStore
    let engine: BehaviorEngine
    let activity = ActivityMonitor()
    let tests = TestRunDetector()
    let music = MusicMonitor()
    let browser = BrowserPeek()
    let touchBarStatus: TouchBarSupport.Status

    private(set) var touchBar: TouchBarSurface?
    private(set) var floating: FloatingSurface?
    private(set) var alerts: AlertsController?
    private(set) var ai: AIController?
    private var statusMenu: StatusMenu?
    private let hotKeys = HotKeys()
    private var settingsWindow: SettingsWindowController?

    private var animationTimer: Timer?
    private var brainTimer: Timer?
    private var lastAnimationTick = CACurrentMediaTime()
    private var lastBrowserPeek = Date.distantPast
    private var paused = false
    private var activityStarted = false
    private var idleSeconds: Double = 0
    private var cancellables: Set<AnyCancellable> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    /// The alert whose bubble was last shown on the floating window.
    private var alertBubble: (key: String, text: String)?
    /// Bumped whenever Aster starts or stops talking, so a late AI line can
    /// tell that something newer happened.
    private var speechSerial = 0
    private let log = Logger(subsystem: "dev.aster.companion", category: "companion")

    var settings: AsterSettings { settingsStore.settings }

    init(options: LaunchOptions) {
        self.options = options
        settingsStore = SettingsStore()
        notesStore = NotesStore(url: settingsStore.notesURL)
        engine = BehaviorEngine()
        touchBarStatus = TouchBarSupport.detect()
    }

    // MARK: - Lifecycle

    func start() {
        log.info("Touch Bar hardware: \(self.touchBarStatus.hardware) (\(self.touchBarStatus.hardwareSignal, privacy: .public)), system tray API: \(self.touchBarStatus.systemTrayAPI)")

        notesStore.onChange = { [weak self] old, new in self?.notesChanged(old: old, new: new) }
        notesStore.start()
        engine.updateNotes(notesStore.document)
        engine.config = Self.behaviorConfig(from: settings)

        activity.onEvent = { [weak self] e in self?.handle(e) }
        tests.onEvent = { [weak self] e in self?.handle(e) }
        music.onEvent = { [weak self] e in self?.handle(e) }

        statusMenu = StatusMenu(companion: self)
        configureSurfaces()
        let ai = AIController(companion: self)
        self.ai = ai
        let alerts = options.alertsDirectory.map {
            AlertsController(companion: self, directory: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath))
        } ?? AlertsController(companion: self)
        self.alerts = alerts
        alerts.start()
        ai.start()
        configureAwareness()
        configureHotKeys()

        settingsStore.$settings
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.settingsChanged() }
            .store(in: &cancellables)

        observeScreenState()
        startTimers()
        log.info("Open at login: \(LaunchAtLogin.statusText, privacy: .public) — \(Bundle.main.bundlePath, privacy: .public)")
        dispatch(engine.start(now: Date()))
        // Learn what you are doing right now (the hello bubble blocks any extra speech).
        if settings.awarenessEnabled, let app = activity.frontmost { handle(.appActivated(app)) }
    }

    private func startTimers() {
        brainTimer?.invalidate()
        lastAnimationTick = CACurrentMediaTime()
        setFrameRate(12, force: true)
        let brain = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.brainTick() }
        brain.tolerance = 0.2
        RunLoop.main.add(brain, forMode: .common)
        brainTimer = brain
    }

    /// Stop all drawing while the screen is off or the session is locked.
    private func observeScreenState() {
        let center = NSWorkspace.shared.notificationCenter
        let pause: (Notification) -> Void = { [weak self] _ in
            self?.paused = true
            self?.animationTimer?.invalidate()
        }
        let resume: (Notification) -> Void = { [weak self] _ in
            guard let self, self.paused else { return }
            self.paused = false
            self.startTimers()
        }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main, using: pause))
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main, using: resume))
        }
    }

    func shutdown() {
        touchBar?.uninstall()
        settingsStore.saveNow()
    }

    // MARK: - Surfaces

    /// Can this Mac show Aster in the Touch Bar at all?
    var touchBarAvailable: Bool { !options.noTouchBar && touchBarStatus.usable }

    var wantsTouchBar: Bool {
        touchBarAvailable && [.auto, .touchBar, .both].contains(settings.home)
    }

    var wantsFloating: Bool {
        if options.forceFloating { return true }
        switch settings.home {
        case .dock, .both: return true
        case .auto, .touchBar: return !wantsTouchBar // never leave Aster homeless
        }
    }

    /// Where Aster lives (menu, Settings, aster://home/…).
    func setHome(_ home: Home) {
        settingsStore.update { $0.home = home }
    }

    private func configureSurfaces() {
        if wantsTouchBar {
            if touchBar == nil {
                let surface = TouchBarSurface(companion: self)
                surface.animator.onEvent = { [weak self] e in self?.animatorEvent(e) }
                surface.install()
                syncBody(surface.animator)
                touchBar = surface
            }
            touchBar?.popOutEnabled = settings.touchBarPopOut
            touchBar?.autoCollapseAfter = settings.touchBarAutoCollapse
            touchBar?.showEscButton = settings.touchBarEscButton
            touchBar?.pinned = settings.touchBarPinned
        } else if let surface = touchBar {
            surface.uninstall()
            touchBar = nil
        }

        // Switching between "on the Dock" and "anywhere" rebuilds the window.
        if let surface = floating, surface.placement != settings.floatingPlacement {
            surface.hide()
            floating = nil
        }
        if wantsFloating {
            if floating == nil {
                let surface = FloatingSurface(companion: self, scale: settings.floatingScale, placement: settings.floatingPlacement)
                surface.dockPosition = settings.dockPosition
                syncBody(surface.animator)
                let origin = settings.floatingX.flatMap { x in settings.floatingY.map { CGPoint(x: x, y: $0) } }
                surface.show(at: origin)
                floating = surface
            }
            // Only one body reports bug catches, or each one counts twice.
            floating?.animator.onEvent = touchBar == nil ? { [weak self] e in self?.animatorEvent(e) } : nil
            floating?.setAlwaysOnTop(settings.floatingAlwaysOnTop)
            floating?.setScale(settings.floatingScale)
        } else if let surface = floating {
            surface.hide()
            floating = nil
        }
        statusMenu?.refreshIcon(face: engine.isAsleep ? .sleeping : engine.mood)
    }

    /// A newly created body starts in the brain's current state.
    private func syncBody(_ animator: Animator) {
        animator.apply(.mood(engine.mood))
        for slot in AccessorySlot.allCases {
            if let a = engine.outfit[slot] { animator.apply(.wear(a)) }
        }
        if engine.isAsleep { animator.apply(.sleep) }
        if engine.nowPlaying != nil { animator.apply(.groove(true)) }
    }

    private var animators: [Animator] {
        [touchBar?.animator, floating?.animator].compactMap { $0 }
    }

    // MARK: - Ticks

    private func animationTick() {
        let now = CACurrentMediaTime()
        let dt = now - lastAnimationTick
        lastAnimationTick = now

        if let touchBar {
            if settings.watchCursor && idleSeconds < 4, let screen = NSScreen.main {
                let x = (NSEvent.mouseLocation.x - screen.frame.minX) / max(1, screen.frame.width)
                touchBar.animator.gazeTarget = (x < 0.33 ? -1 : (x > 0.66 ? 1 : 0), -1)
            } else {
                touchBar.animator.gazeTarget = nil
            }
            touchBar.tick(dt: dt, idleSeconds: idleSeconds)
        }
        floating?.tick(dt: dt, watchCursor: settings.watchCursor, idleSeconds: idleSeconds)
        adaptFrameRate()
    }

    // MARK: - Frame rate

    private var frameRate: Double = 0

    /// 12 fps while something moves, 6 for drifting particles / speech,
    /// 4 when Aster is just sitting there blinking. Keeps idle CPU near zero.
    private func adaptFrameRate() {
        let bodies = animators
        let moving = bodies.contains { $0.isWalking || $0.isHeld || $0.currentAction != nil }
            || (touchBar?.isExpanded ?? false) && bodies.contains { $0.isBusy }
        let drifting = bodies.contains { $0.isBusy || $0.speech != nil }
        setFrameRate(moving ? 12 : (drifting ? 6 : 4))
    }

    private func setFrameRate(_ fps: Double, force: Bool = false) {
        guard force || fps != frameRate, !paused else { return }
        frameRate = fps
        animationTimer?.invalidate()
        let timer = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in self?.animationTick() }
        timer.tolerance = 0.2 / fps
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    /// Something must have started moving (a directive or a touch): speed up now.
    private func wakeFrameRate() {
        if frameRate < 12 { setFrameRate(12) }
    }

    private func brainTick() {
        let now = Date()
        idleSeconds = ActivityMonitor.idleSeconds()
        dispatch(engine.tick(now: now, idleSeconds: idleSeconds))
        alerts?.tick(now: now)

        if settings.awarenessEnabled && settings.browserAwareness,
           now.timeIntervalSince(lastBrowserPeek) >= 6,
           let app = activity.frontmost, app.kind == .browser, BrowserPeek.isSupported(app.bundleID) {
            lastBrowserPeek = now
            browser.currentHost(bundleID: app.bundleID) { [weak self] host in
                guard let self, let host else { return }
                self.handle(.browsing(SiteCatalog.kind(forHost: host), host: host))
            }
        }
    }

    // MARK: - Brain I/O

    func dispatch(_ directives: [Directive]) {
        guard !directives.isEmpty else { return }
        wakeFrameRate()
        for d in directives {
            switch d {
            case .say, .stopSpeaking: speechSerial += 1
            default: break
            }
            // Let the AI (if set up) put this situation in fresh words. The
            // body reacts right away; the words follow a moment later — unless
            // something newer was said meanwhile or Aster went quiet.
            if case .say(let speech) = d, speech.context != nil, let ai, ai.isReady {
                let serial = speechSerial
                ai.rewrite(speech) { [weak self] final in
                    guard let self, serial == self.speechSerial,
                          !self.engine.isAsleep, !self.engine.isQuiet(at: Date()) else { return }
                    self.speak(final)
                }
                continue
            }
            touchBar?.apply(d)
            if case .say = d, floatingShowsAlert {
                // Keep the alert bubble up; the Touch Bar still gets the line.
            } else {
                floating?.apply(d)
            }
            switch d {
            case .mood(let face): statusMenu?.refreshIcon(face: engine.isAsleep ? .sleeping : face)
            case .sleep: statusMenu?.refreshIcon(face: .sleeping)
            case .wake: statusMenu?.refreshIcon(face: engine.mood)
            case .say(let s): log.info("says: \(s.text, privacy: .public)")
            default: break
            }
        }
    }

    private func speak(_ speech: Speech) {
        touchBar?.apply(.say(speech))
        if !floatingShowsAlert { floating?.apply(.say(speech)) }
        log.info("says: \(speech.text, privacy: .public)")
        wakeFrameRate()
    }

    func handle(_ event: AwarenessEvent) {
        if case .appActivated = event { touchBar?.ensurePresence() }
        log.debug("event: \(String(describing: event), privacy: .public)")
        dispatch(engine.handle(event, now: Date()))
    }

    func interact(_ interaction: Interaction) {
        dispatch(engine.interact(interaction, now: Date()))
    }

    // MARK: - Alerts

    /// An alert (or one of its re-appearances) is due right now.
    func alertShown(_ inst: AlertInstance, showIndex: Int) {
        animators.forEach { $0.apply(.perform(.wave)) }
        touchBar?.setAlert(alerts?.top)
        touchBar?.presentAlert(for: alerts?.config.showOnTouchBarSeconds ?? 60)
        // On the Dock (or floating), the alert is a bubble — click it for Done.
        let text = "⏰ " + inst.alert.label + "  ✓"
        alertBubble = (inst.key, text)
        speechSerial += 1
        floating?.apply(.say(Speech(text, style: .reminder, duration: alerts?.config.showOnTouchBarSeconds ?? 60)))
        statusMenu?.rebuild()
        wakeFrameRate()
    }

    func alertDone(_ inst: AlertInstance) {
        for animator in animators {
            animator.apply(.flash(.happy, seconds: 2))
            animator.apply(.perform(.nod))
            animator.apply(.burst(.sparkles))
        }
        if alertBubble?.key == inst.key {
            if floatingShowsAlert { floating?.apply(.stopSpeaking) }
            alertBubble = nil
        }
        statusMenu?.rebuild()
        wakeFrameRate()
    }

    func openAlertsFile() {
        guard let url = alerts?.alertsFile.url else { return }
        alerts?.alertsFile.ensureExists()
        NSWorkspace.shared.open(url)
    }

    func openPhrasesFile() {
        guard let url = alerts?.phrasesFile?.url else { return }
        NSWorkspace.shared.open(url)
    }

    private func animatorEvent(_ event: AnimatorEvent) {
        switch event {
        case .bugCaught: interact(.bugCaught)
        case .bugEscaped: interact(.bugEscaped)
        case .landed: break
        }
    }

    private func notesChanged(old: NotesDocument, new: NotesDocument) {
        engine.updateNotes(new)
        for item in NotesDocument.newlyCompleted(old: old, new: new) {
            handle(.taskCompleted(item.text))
        }
    }

    // MARK: - Settings

    static func behaviorConfig(from s: AsterSettings) -> BehaviorConfig {
        var c = BehaviorConfig()
        c.autonomous = s.autonomous
        c.activityLevel = s.activityLevel
        c.chattiness = s.chattiness
        c.remindersEnabled = s.remindersEnabled
        c.reminderInterval = s.reminderIntervalMinutes * 60
        c.quietHours = s.quietHoursEnabled ? QuietHours(start: s.quietStart, end: s.quietEnd) : nil
        c.doNotDisturbUntil = s.doNotDisturbUntil
        c.meetingMode = s.meetingMode
        c.reactToApps = s.awarenessEnabled && s.reactToApps
        c.reactToMusic = s.awarenessEnabled && s.reactToMusic
        c.sleepAfterIdle = s.sleepAfterIdleMinutes * 60
        return c
    }

    private func settingsChanged() {
        let newConfig = Self.behaviorConfig(from: settings)
        if newConfig != engine.config { engine.config = newConfig }
        if notesStore.url != settingsStore.notesURL { notesStore.move(to: settingsStore.notesURL) }
        configureSurfaces()
        configureAwareness()
        configureHotKeys()
        touchBar?.refreshAutoButton()
        statusMenu?.rebuild()
    }

    private func configureAwareness() {
        activity.setIdleThresholds([90, settings.sleepAfterIdleMinutes * 60])
        activity.trackSessions = settings.awarenessEnabled && settings.trackCodingSessions
        if !activityStarted {
            activityStarted = true
            activity.start()
        }
        if settings.awarenessEnabled && settings.detectTests { tests.start() } else { tests.stop() }
        if settings.awarenessEnabled && settings.reactToMusic {
            music.start()
        } else if music.isRunning {
            music.stop()
            dispatch([.groove(false)])
        }
    }

    private func configureHotKeys() {
        hotKeys.unregisterAll()
        guard settings.hotkeysEnabled else { return }
        for shortcut in Shortcut.allCases {
            hotKeys.register(shortcut) { [weak self] in self?.perform(shortcut) }
        }
    }

    func perform(_ shortcut: Shortcut) {
        switch shortcut {
        case .say: interact(.nextSentence)
        case .remind: interact(.nextReminder)
        case .notes: openNotes()
        case .autonomous: toggleAutonomous()
        case .doNotDisturb: toggleDoNotDisturb()
        case .floating: toggleFloating()
        case .stage: touchBar?.toggle()
        }
    }

    // MARK: - User actions

    func toggleAutonomous() {
        let on = !settings.autonomous
        settingsStore.update { $0.autonomous = on }
        interact(.say(on ? "Free will: restored." : "Okay, I'll sit still. Mostly."))
    }

    func setDoNotDisturb(minutes: Double?) {
        settingsStore.update { $0.doNotDisturbUntil = minutes.map { Date().addingTimeInterval($0 * 60) } }
        engine.config = Self.behaviorConfig(from: settings)
        if minutes != nil {
            dispatch([.stopSpeaking, .flash(.serious, seconds: 2), .perform(.nod)])
        } else {
            interact(.say("I'm back! Did you miss me?"))
        }
    }

    func toggleDoNotDisturb() {
        setDoNotDisturb(minutes: settings.isDoNotDisturb ? nil : 60)
    }

    /// ⌃⌥F: add or remove the desktop/Dock Aster (never both homes off).
    func toggleFloating() {
        if floating != nil {
            setHome(touchBarAvailable ? .touchBar : .dock)
        } else {
            setHome(touchBarAvailable ? .both : .dock)
        }
    }

    func floatingMoved(_ surface: FloatingSurface) {
        let fraction = min(1, max(0, surface.dockFraction))
        if surface.placement == .dock { surface.dockPosition = fraction }
        settingsStore.update {
            if surface.placement == .dock {
                $0.dockPosition = fraction
            } else {
                $0.floatingX = surface.origin.x
                $0.floatingY = surface.origin.y
            }
        }
    }

    /// Is the floating window still showing the last alert's bubble?
    private var floatingShowsAlert: Bool {
        guard let bubble = alertBubble, let speech = floating?.animator.speech else { return false }
        return speech.style == .reminder && speech.text == bubble.text
    }

    /// Clicking an alert bubble marks that alert Done; otherwise it's a poke.
    func floatingBubbleClicked() {
        guard floatingShowsAlert, let key = alertBubble?.key else { return interact(.poke) }
        alerts?.done(key: key)
        floating?.apply(.stopSpeaking)
        alertBubble = nil
    }

    func openNotes() {
        notesStore.ensureExists()
        NSWorkspace.shared.open(notesStore.url)
    }

    func revealNotes() {
        notesStore.ensureExists()
        NSWorkspace.shared.activateFileViewerSelecting([notesStore.url])
    }

    func reloadNotes() {
        notesStore.reload()
        let count = notesStore.document.items.count
        interact(.say("Reloaded! \(count) notes in my brain."))
    }

    /// Start Aster automatically when you log in (and so after a restart).
    func setOpenAtLogin(_ on: Bool) {
        if let error = LaunchAtLogin.set(on) {
            log.error("Open at login failed: \(error, privacy: .public)")
            interact(.say("Couldn't change that: \(error)"))
        } else {
            log.info("Open at login: \(LaunchAtLogin.statusText, privacy: .public)")
            interact(.say(on ? "I'll be here every time you log in." : "Okay, I won't start at login."))
        }
        statusMenu?.rebuild()
    }

    func openSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(companion: self) }
        settingsWindow?.show()
    }

    func askCustomReminder() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Remind me…"
        alert.informativeText = "What should Aster remind you about, and when?"
        let text = NSTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24))
        text.placeholderString = "Stretch, check the build, call mom…"
        let minutes = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        minutes.addItems(withTitles: ["in 5 minutes", "in 10 minutes", "in 25 minutes", "in 45 minutes", "in 1 hour", "in 2 hours"])
        minutes.selectItem(at: 2)
        let stack = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        stack.addSubview(text)
        stack.addSubview(minutes)
        alert.accessoryView = stack
        alert.addButton(withTitle: "Remind Me")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = text
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let values: [Double] = [5, 10, 25, 45, 60, 120]
        let value = values[max(0, minutes.indexOfSelectedItem)]
        let message = text.stringValue.trimmingCharacters(in: .whitespaces)
        interact(.remindIn(minutes: value, text: message.isEmpty ? nil : message))
    }

    /// Sends a real Esc key press (stage Esc button). Needs Accessibility —
    /// requested only when you first use it.
    func sendEscapeKey() {
        guard Permissions.accessibilityTrusted(prompt: true) else {
            interact(.say("I need Accessibility permission to press Esc for you."))
            return
        }
        touchBar?.collapse()
        let src = CGEventSource(stateID: .hidSystemState)
        CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: false)?.post(tap: .cghidEventTap)
    }

    func makeMenu() -> NSMenu {
        StatusMenu.buildMenu(for: self)
    }

    var statusText: String { engine.status(now: Date()) }
}
