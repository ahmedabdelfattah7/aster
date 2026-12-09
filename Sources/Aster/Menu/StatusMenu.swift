import AppKit
import AsterBehavior
import AsterCharacter
import AsterStorage

/// Menu bar item: the control panel. Also used as the right-click menu of
/// the floating companion.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private weak var companion: Companion?
    private var iconCache: [Face: NSImage] = [:]
    private var currentFace: Face?

    init(companion: Companion) {
        self.companion = companion
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.button?.toolTip = "Aster"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refreshIcon(face: .happy)
    }

    func refreshIcon(face: Face) {
        guard face != currentFace else { return }
        currentFace = face
        let image = iconCache[face] ?? PixelPainter.image(face: face, pointSize: 18, outline: false)
        iconCache[face] = image
        item.button?.image = image
    }

    func rebuild() {
        if let menu = item.menu { menuNeedsUpdate(menu) }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let companion else { return }
        let fresh = Self.buildMenu(for: companion)
        menu.removeAllItems()
        for i in fresh.items {
            fresh.removeItem(i)
            menu.addItem(i)
        }
    }

    // MARK: Building

    static func buildMenu(for c: Companion) -> NSMenu {
        let menu = NSMenu()
        let s = c.settings

        let header = NSMenuItem(title: "Aster — \(c.statusText)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        if let alert = c.alerts?.top {
            menu.addItem(action("✓ Done: \(alert.alert.label)") { c.alerts?.done() })
            menu.addItem(.separator())
        }
        menu.addItem(action("Say Something", key: " ", mods: [.control, .option]) { c.interact(.nextSentence) })

        let remind = NSMenu()
        remind.addItem(action("Next Reminder from Notes", key: "r", mods: [.control, .option]) { c.interact(.nextReminder) })
        remind.addItem(.separator())
        for (title, minutes) in [("In 10 Minutes", 10.0), ("In 25 Minutes (focus)", 25), ("In 1 Hour", 60)] {
            remind.addItem(action(title) { c.interact(.remindIn(minutes: minutes, text: nil)) })
        }
        remind.addItem(action("Custom Reminder…") { c.askCustomReminder() })
        menu.addItem(submenu("Remind Me", remind))

        let faces = NSMenu()
        for face in Face.allCases {
            faces.addItem(action("\(face.emoji)  \(face.displayName)") { c.interact(.setFace(face)) })
        }
        menu.addItem(submenu("Make a Face", faces))

        let tricks = NSMenu()
        for trick in CharacterAction.tricks {
            tricks.addItem(action(trick.displayName) { c.interact(.perform(trick)) })
        }
        menu.addItem(submenu("Do a Trick", tricks))
        menu.addItem(.separator())

        menu.addItem(toggle("Autonomous Mode", on: s.autonomous, key: "a", mods: [.control, .option]) { c.toggleAutonomous() })

        let dnd = NSMenu()
        if s.isDoNotDisturb, let until = s.doNotDisturbUntil {
            let info = NSMenuItem(title: "On until \(until.formatted(date: .omitted, time: .shortened))", action: nil, keyEquivalent: "")
            info.isEnabled = false
            dnd.addItem(info)
            dnd.addItem(action("Turn Off") { c.setDoNotDisturb(minutes: nil) })
            dnd.addItem(.separator())
        }
        dnd.addItem(action("For 30 Minutes") { c.setDoNotDisturb(minutes: 30) })
        dnd.addItem(action("For 1 Hour", key: "d", mods: [.control, .option]) { c.setDoNotDisturb(minutes: 60) })
        dnd.addItem(action("For 3 Hours") { c.setDoNotDisturb(minutes: 180) })
        dnd.addItem(action("Until Tomorrow") {
            let tomorrow = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0,
                                                 of: Date().addingTimeInterval(86400)) ?? Date().addingTimeInterval(43200)
            c.setDoNotDisturb(minutes: tomorrow.timeIntervalSinceNow / 60)
        })
        let dndItem = submenu("Do Not Disturb", dnd)
        dndItem.state = s.isDoNotDisturb ? .on : .off
        menu.addItem(dndItem)

        menu.addItem(toggle("Screen Awareness", on: s.awarenessEnabled) {
            c.settingsStore.update { $0.awarenessEnabled.toggle() }
        })
        menu.addItem(.separator())

        if c.touchBar != nil {
            menu.addItem(action("Open Touch Bar Stage", key: "t", mods: [.control, .option]) { c.touchBar?.expand(auto: false) })
            menu.addItem(toggle("Keep Stage Open", on: s.touchBarPinned) { c.settingsStore.update { $0.touchBarPinned.toggle() } })
        }
        let homes = NSMenu()
        let choices: [Home] = c.touchBarAvailable ? Home.allCases : [.dock]
        for home in choices {
            let item = action(home.displayName) { c.setHome(home) }
            let current = c.touchBarAvailable ? s.home : .dock
            item.state = current == home ? .on : .off
            homes.addItem(item)
        }
        homes.addItem(.separator())
        homes.addItem(toggle("Stand on the Dock", on: s.floatingPlacement == .dock) {
            c.settingsStore.update { $0.floatingPlacement = $0.floatingPlacement == .dock ? .free : .dock }
        })
        menu.addItem(submenu("Lives In", homes))
        menu.addItem(toggle("Show on Desktop", on: c.floating != nil, key: "f", mods: [.control, .option]) { c.toggleFloating() })
        if c.floating != nil {
            menu.addItem(toggle("Keep on Top", on: s.floatingAlwaysOnTop) {
                c.settingsStore.update { $0.floatingAlwaysOnTop.toggle() }
            })
        }
        menu.addItem(.separator())

        menu.addItem(action("Open Notes File", key: "n", mods: [.control, .option]) { c.openNotes() })
        menu.addItem(action("Reveal Notes in Finder") { c.revealNotes() })
        menu.addItem(action("Reload Notes") { c.reloadNotes() })
        menu.addItem(action("Open Alerts File") { c.openAlertsFile() })
        if let ai = c.ai, ai.hasKey {
            menu.addItem(.separator())
            menu.addItem(toggle("AI Lines (Groq)", on: s.aiEnabled) { c.settingsStore.update { $0.aiEnabled.toggle() } })
            if s.aiEnabled {
                menu.addItem(action("Refresh Phrases with AI") {
                    ai.refreshPhrasesIfStale(force: true) { result in
                        if case .success(let n) = result { c.interact(.say("\(n) fresh phrases, straight from the oven.")) }
                    }
                })
            }
        }
        menu.addItem(action("Open Phrases File") { c.openPhrasesFile() })
        menu.addItem(.separator())
        if LaunchAtLogin.isAvailable {
            menu.addItem(toggle("Open at Login", on: LaunchAtLogin.isEnabled) { c.setOpenAtLogin(!LaunchAtLogin.isEnabled) })
        }
        menu.addItem(action("Settings…", key: ",", mods: [.command]) { c.openSettings() })
        menu.addItem(action("Quit Aster", key: "q", mods: [.command]) { NSApp.terminate(nil) })
        return menu
    }

    private static func action(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = [],
                               _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, keyEquivalent: key, handler: handler)
        item.keyEquivalentModifierMask = mods
        return item
    }

    private static func toggle(_ title: String, on: Bool, key: String = "", mods: NSEvent.ModifierFlags = [],
                               _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = action(title, key: key, mods: mods, handler)
        item.state = on ? .on : .off
        return item
    }

    private static func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// NSMenuItem with a closure instead of target/action.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
