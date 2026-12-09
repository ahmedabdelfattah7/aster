import AppKit
import AsterAwareness
import AsterBehavior
import AsterCharacter
import AsterStorage
import os

struct LaunchOptions {
    var forceFloating = false
    var noTouchBar = false
    var renderGallery: String?
    var renderIconset: String?
    var snapshotTouchBar: String?
    var renderDemo: String?
    /// Use another folder for alerts.json / phrases.json (handy for testing).
    var alertsDirectory: String?

    init(arguments: [String] = CommandLine.arguments) {
        var it = arguments.dropFirst().makeIterator()
        while let arg = it.next() {
            switch arg {
            case "--floating": forceFloating = true
            case "--no-touchbar": noTouchBar = true
            case "--render-gallery": renderGallery = it.next()
            case "--render-iconset": renderIconset = it.next()
            case "--snapshot-touchbar": snapshotTouchBar = it.next()
            case "--render-demo": renderDemo = it.next()
            case "--alerts-dir": alertsDirectory = it.next()
            default: break
            }
        }
    }

    var isOneShot: Bool { renderGallery != nil || renderIconset != nil || snapshotTouchBar != nil || renderDemo != nil }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var companion: Companion?
    /// Keeps App Nap from delaying Aster's timers (alerts must be on time).
    /// Idle system sleep is still allowed.
    private var timerActivity: NSObjectProtocol?
    private let options = LaunchOptions()
    private let log = Logger(subsystem: "dev.aster.companion", category: "app")

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleURLEvent(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if options.isOneShot {
            Gallery.run(options)
            exit(0)
        }
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = Self.makeMainMenu()
        timerActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep], reason: "Timed alerts and reminders")
        let companion = Companion(options: options)
        self.companion = companion
        companion.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        companion?.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        companion?.openSettings()
        return true
    }

    /// Menu-bar apps have no visible menu bar, but text fields still need an
    /// Edit menu: ⌘V/⌘C/⌘X/⌘A/⌘Z are delivered through it. Without this,
    /// pasting into Settings (e.g. the API key field) silently does nothing.
    static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
        }
        func item(_ title: String, _ action: String, _ key: String, _ mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: NSSelectorFromString(action), keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        submenu("Aster", [item("Quit Aster", "terminate:", "q")])
        submenu("Edit", [
            item("Undo", "undo:", "z"),
            item("Redo", "redo:", "z", [.command, .shift]),
            .separator(),
            item("Cut", "cut:", "x"),
            item("Copy", "copy:", "c"),
            item("Paste", "paste:", "v"),
            item("Select All", "selectAll:", "a"),
        ])
        submenu("Window", [item("Close", "performClose:", "w")])
        return main
    }

    // MARK: aster:// URLs

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string) else { return }
        DispatchQueue.main.async { [weak self] in self?.route(url) }
    }

    /// See README → "Shell hooks & URL scheme".
    func route(_ url: URL) {
        guard url.scheme == "aster", let companion else { return }
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        func query(_ name: String) -> String? { parts?.queryItems?.first { $0.name == name }?.value }
        let command = url.host ?? ""
        let path = url.pathComponents.filter { $0 != "/" }
        log.info("URL command: \(command, privacy: .public) \(path, privacy: .public)")

        switch command {
        case "say":
            if let text = query("text"), !text.isEmpty { companion.interact(.say(String(text.prefix(200)))) }
        case "next":
            companion.interact(.nextSentence)
        case "remind":
            if let minutes = query("in").flatMap(Double.init) {
                companion.interact(.remindIn(minutes: minutes, text: query("text")))
            } else {
                companion.interact(.nextReminder)
            }
        case "face":
            if let name = path.first, let face = Face(rawValue: name) { companion.interact(.setFace(face)) }
        case "do":
            if let name = path.first, let action = CharacterAction(rawValue: name) { companion.interact(.perform(action)) }
        case "alerts":
            switch path.first {
            case "done": companion.alerts?.done()
            case "phrase": companion.alerts?.nextPhrase()
            default: break
            }
        case "celebrate":
            companion.interact(.perform(.celebrate))
        case "ai":
            if path.first == "phrases" { companion.ai?.refreshPhrasesIfStale(force: true) }
        case "home":
            let map: [String: Home] = ["auto": .auto, "touchbar": .touchBar, "dock": .dock, "both": .both]
            if let name = path.first, let home = map[name.lowercased()] { companion.setHome(home) }
        case "login":
            companion.setOpenAtLogin(query("enable") != "0")
        case "stage":
            companion.touchBar?.toggle()
        case "event":
            let status = query("status")?.lowercased()
            let ok = ["pass", "passed", "ok", "success", "0", "true"].contains(status ?? "")
            switch path.first {
            case "tests":
                let tool = query("tool") ?? "tests"
                if status == "start" {
                    companion.handle(.testsStarted(tool: tool))
                } else {
                    companion.handle(.testsFinished(tool: tool, outcome: ok ? .passed : .failed))
                }
            case "build": companion.handle(.buildFinished(success: ok))
            case "commit": companion.handle(.committed)
            case "task": companion.handle(.taskCompleted(query("name") ?? "a task"))
            default: break
            }
        case "debug":
            // Simulate awareness events (handy for trying reactions).
            switch path.first {
            case "app":
                if let id = query("bundle") {
                    companion.handle(.appActivated(AppInfo(bundleID: id, name: id, kind: AppCatalog.kind(forBundleID: id))))
                }
            case "launch":
                if let id = query("bundle") {
                    companion.handle(.appLaunched(AppInfo(bundleID: id, name: id, kind: AppCatalog.kind(forBundleID: id))))
                }
            case "music":
                let player: MusicPlayer = query("player") == "applemusic" ? .appleMusic : .spotify
                companion.handle(.music(NowPlaying(player: player, isPlaying: query("state") != "paused",
                                                   track: query("track"), artist: query("artist"))))
            case "site":
                if let host = query("host") { companion.handle(.browsing(SiteCatalog.kind(forHost: host), host: host)) }
            case "idle":
                companion.handle(.userIdle(seconds: query("seconds").flatMap(Double.init) ?? 600))
            case "back":
                companion.handle(.userReturned(afterSeconds: query("seconds").flatMap(Double.init) ?? 600))
            case "session":
                companion.handle(.codingMilestone(minutes: query("minutes").flatMap(Int.init) ?? 180))
            case "page":
                companion.touchBar?.show(page: query("name") ?? "main")
            default: break
            }
        default:
            break
        }
    }
}

@main
enum AsterMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
