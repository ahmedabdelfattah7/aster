import AppKit
import AsterAI
import AsterAwareness
import AsterBehavior
import AsterStorage
import SwiftUI

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let model: SettingsModel

    init(companion: Companion) {
        model = SettingsModel(companion: companion)
        let hosting = NSHostingController(rootView: SettingsView(model: model, store: companion.settingsStore))
        window = NSWindow(contentViewController: hosting)
        window.title = "Aster Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 560, height: 520))
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self
    }

    func show() {
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        model.stopRefreshing()
    }
}

/// Read-only status + actions for the settings UI.
final class SettingsModel: ObservableObject {
    weak var companion: Companion?
    @Published var journal: [JournalEntry] = []
    @Published var notesSummary: [(String, Int)] = []
    @Published var notesWarnings: [String] = []
    @Published var notesPath = ""
    @Published var launchAtLogin = false
    @Published var launchAtLoginError: String?
    @Published var browserPermissions: [(String, String)] = []
    @Published var accessibility = false
    @Published var status = ""
    @Published var aiHasKey = false
    @Published var aiKeyInput = ""
    @Published var aiResult: String?
    @Published var aiTesting = false
    @Published var aiFreshCount = 0
    private var timer: Timer?

    init(companion: Companion) {
        self.companion = companion
    }

    var touchBar: TouchBarSupport.Status? { companion?.touchBarStatus }

    func refresh() {
        guard let c = companion else { return }
        journal = c.engine.journal.reversed()
        notesSummary = c.notesStore.document.countsByCategory
        notesWarnings = c.notesStore.document.warnings + [c.notesStore.lastError].compactMap { $0 }
        notesPath = c.notesStore.url.path
        launchAtLogin = LaunchAtLogin.isEnabled
        accessibility = Permissions.accessibilityTrusted(prompt: false)
        status = c.statusText
        refreshAI()
        refreshBrowserPermissions()
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                guard let self, let c = self.companion else { return }
                self.journal = c.engine.journal.reversed()
                self.status = c.statusText
                self.notesSummary = c.notesStore.document.countsByCategory
            }
        }
    }

    func stopRefreshing() {
        timer?.invalidate()
        timer = nil
    }

    func refreshBrowserPermissions() {
        let apps = BrowserPeek.runningSupportedBrowsers()
        DispatchQueue.global(qos: .utility).async {
            let result = apps.compactMap { app -> (String, String)? in
                guard let id = app.bundleIdentifier else { return nil }
                return (app.localizedName ?? id, BrowserPeek.permission(for: id, ask: false).rawValue)
            }
            DispatchQueue.main.async { self.browserPermissions = result }
        }
    }

    /// Triggers the macOS Automation prompt — only from an explicit click.
    func requestBrowserAccess() {
        let apps = BrowserPeek.runningSupportedBrowsers()
        DispatchQueue.global(qos: .userInitiated).async {
            for app in apps {
                if let id = app.bundleIdentifier { _ = BrowserPeek.permission(for: id, ask: true) }
            }
            DispatchQueue.main.async { self.refreshBrowserPermissions() }
        }
    }

    func refreshAI() {
        aiHasKey = companion?.ai?.hasKey ?? false
        aiFreshCount = companion?.ai?.freshPhrases.count ?? 0
        if aiResult == nil, let error = companion?.ai?.lastError { aiResult = "Last error: \(error)" }
    }

    func saveKey() {
        guard let ai = companion?.ai else { return }
        aiResult = "Saving…"
        ai.saveKey(aiKeyInput) { [weak self] saved in
            self?.aiResult = saved ? "Saved to your Keychain." : "Couldn't save the key."
            self?.refreshAI()
        }
        aiKeyInput = ""
    }

    func removeKey() {
        companion?.ai?.removeKey()
        aiResult = "Key removed."
        refreshAI()
    }

    func testAI() {
        aiTesting = true
        aiResult = nil
        companion?.ai?.test { [weak self] message in
            self?.aiTesting = false
            self?.aiResult = message
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        launchAtLoginError = LaunchAtLogin.set(on)
        launchAtLogin = LaunchAtLogin.isEnabled
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var store: SettingsStore

    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            behavior.tabItem { Label("Behavior", systemImage: "figure.walk") }
            awareness.tabItem { Label("Awareness", systemImage: "eye") }
            notes.tabItem { Label("Notes", systemImage: "note.text") }
            aiTab.tabItem { Label("AI", systemImage: "sparkles") }
            diagnostics.tabItem { Label("Diary", systemImage: "book") }
        }
        .padding(16)
        .frame(width: 560, height: 520)
    }

    // MARK: General

    private var general: some View {
        Form {
            Section("Where Aster lives") {
                if model.touchBar?.usable ?? false {
                    Picker("Home", selection: $store.settings.home) {
                        ForEach(Home.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Text("Automatic = the Touch Bar on this Mac. Choose “On the Dock” to have Aster stand on top of your Dock instead, or both.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    LabeledContent("Home", value: "On the Dock")
                    Text("This Mac has no Touch Bar, so Aster lives on top of your Dock.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Touch Bar") {
                if let tb = model.touchBar {
                    LabeledContent("Hardware", value: tb.hardware ? "Touch Bar detected ✓" : "No Touch Bar")
                    LabeledContent("Always-visible mode", value: tb.systemTrayAPI ? "Available ✓" : "Unavailable on this macOS")
                    if tb.hardware && tb.controlStripHidden {
                        Text("Your Touch Bar is set to hide the Control Strip (\(tb.presentationMode)). Aster lives there — switch it in System Settings → Keyboard → Touch Bar Settings.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if tb.usable && store.settings.home != .dock {
                        Toggle("Pop out the stage when Aster talks", isOn: $store.settings.touchBarPopOut)
                        Stepper("Fold the stage after \(Int(store.settings.touchBarAutoCollapse)) s idle",
                                value: $store.settings.touchBarAutoCollapse, in: 10...300, step: 5)
                        Toggle("Keep the stage open (alerts & phrases always visible)", isOn: $store.settings.touchBarPinned)
                        Toggle("Show an Esc key on the stage (needs Accessibility)", isOn: $store.settings.touchBarEscButton)
                        if store.settings.touchBarEscButton && !model.accessibility {
                            Button("Open Accessibility Settings…") { Permissions.openAccessibilitySettings() }
                        }
                    }
                }
            }
            Section("On the desktop") {
                Picker("Aster stands", selection: $store.settings.floatingPlacement) {
                    Text("On top of the Dock").tag(FloatingPlacement.dock)
                    Text("Anywhere (drag to move)").tag(FloatingPlacement.free)
                }
                Text("On the Dock, Aster walks along its top edge. Drag it sideways to choose its spot; click an alert bubble to mark it Done.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Keep on top of other windows", isOn: $store.settings.floatingAlwaysOnTop)
                Stepper("Size: \(store.settings.floatingScale)×", value: $store.settings.floatingScale, in: 3...7)
            }
            Section("System") {
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                if let error = model.launchAtLoginError { Text(error).font(.caption).foregroundStyle(.red) }
                Toggle("Global keyboard shortcuts", isOn: $store.settings.hotkeysEnabled)
                if store.settings.hotkeysEnabled {
                    ForEach(Shortcut.allCases, id: \.rawValue) { s in
                        LabeledContent(s.title, value: s.display).font(.caption)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Behavior

    private var behavior: some View {
        Form {
            Section("Personality") {
                Toggle("Autonomous mode (does things on its own)", isOn: $store.settings.autonomous)
                LabeledContent("Activity") {
                    Slider(value: $store.settings.activityLevel, in: 0...1) { EmptyView() } minimumValueLabel: {
                        Text("Calm").font(.caption)
                    } maximumValueLabel: { Text("Hyper").font(.caption) }
                }
                LabeledContent("Chattiness") {
                    Slider(value: $store.settings.chattiness, in: 0...1) { EmptyView() } minimumValueLabel: {
                        Text("Quiet").font(.caption)
                    } maximumValueLabel: { Text("Chatty").font(.caption) }
                }
                Stepper("Falls asleep after \(Int(store.settings.sleepAfterIdleMinutes)) min idle",
                        value: $store.settings.sleepAfterIdleMinutes, in: 1...60)
            }
            Section("Reminders") {
                Toggle("Show reminders from my notes", isOn: $store.settings.remindersEnabled)
                Stepper("Every \(Int(store.settings.reminderIntervalMinutes)) minutes",
                        value: $store.settings.reminderIntervalMinutes, in: 5...240, step: 5)
                Text("Items with “@every 30m” or “@at 17:30” in the notes file keep their own schedule.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Peace and quiet") {
                Toggle("Quiet hours (Aster sleeps, no pop-ups)", isOn: $store.settings.quietHoursEnabled)
                if store.settings.quietHoursEnabled {
                    HStack {
                        TimePicker(title: "From", minutes: $store.settings.quietStart)
                        TimePicker(title: "to", minutes: $store.settings.quietEnd)
                    }
                }
                Toggle("Meeting mode (quiet while Zoom/FaceTime/Meet is in front)", isOn: $store.settings.meetingMode)
                LabeledContent("Do Not Disturb", value: store.settings.isDoNotDisturb
                               ? "until \(store.settings.doNotDisturbUntil!.formatted(date: .omitted, time: .shortened))" : "Off")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Awareness

    private var awareness: some View {
        Form {
            Section {
                Toggle("Screen awareness", isOn: $store.settings.awarenessEnabled)
                Text("Aster never records your screen. It only sees which app is in front (its bundle ID) and how many seconds since you last typed or moved the mouse. No permissions needed, nothing leaves your Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Signals") {
                Toggle("React to apps (Xcode, Terminal, Claude, Antigravity…)", isOn: $store.settings.reactToApps)
                Toggle("Groove along to Spotify & Apple Music", isOn: $store.settings.reactToMusic)
                Toggle("Track coding sessions (break reminders)", isOn: $store.settings.trackCodingSessions)
                Toggle("Notice test runs (process names)", isOn: $store.settings.detectTests)
                Toggle("Eyes follow the mouse cursor", isOn: $store.settings.watchCursor)
            }
            .disabled(!store.settings.awarenessEnabled)
            Section("Browser awareness (opt-in)") {
                Toggle("Peek at the current website's domain", isOn: $store.settings.browserAwareness)
                Text("Lets Aster react to YouTube & friends. Asks the browser for the active tab's address via AppleScript; only the domain is used, matched against a local list, never stored. Needs macOS Automation permission per browser — Aster asks only when you click below. Firefox isn't supported.")
                    .font(.caption).foregroundStyle(.secondary)
                if store.settings.browserAwareness {
                    ForEach(model.browserPermissions, id: \.0) { name, state in
                        LabeledContent(name, value: state)
                    }
                    HStack {
                        Button("Allow running browsers…") { model.requestBrowserAccess() }
                        Button("Automation Settings…") { Permissions.openAutomationSettings() }
                    }
                }
            }
            .disabled(!store.settings.awarenessEnabled)
        }
        .formStyle(.grouped)
    }

    // MARK: AI

    private var aiTab: some View {
        Form {
            Section {
                Toggle("Use AI for fresher lines (Groq)", isOn: $store.settings.aiEnabled)
                Text("When on, Aster asks Groq to put what just happened in fresh words, and writes a new batch of ticker phrases once a day. Without a key, or offline, Aster uses its built-in lines. Alerts never use AI.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("API key") {
                LabeledContent("Status", value: model.aiHasKey ? "Key saved in Keychain ✓" : "No key yet")
                SecureField("Paste your Groq API key (gsk_…)", text: $model.aiKeyInput)
                HStack {
                    Button("Save to Keychain") { model.saveKey() }.disabled(model.aiKeyInput.isEmpty)
                    Button("Test") { model.testAI() }.disabled(!model.aiHasKey || model.aiTesting)
                    if model.aiHasKey { Button("Remove Key", role: .destructive) { model.removeKey() } }
                    Spacer()
                    Link("Get a key", destination: URL(string: "https://console.groq.com/keys")!)
                }
                if model.aiTesting { ProgressView().controlSize(.small) }
                if let result = model.aiResult { Text(result).font(.caption).textSelection(.enabled) }
            }
            Section("Voice") {
                Picker("Language", selection: $store.settings.aiLanguage) {
                    ForEach(AILanguage.allCases, id: \.rawValue) { Text($0.displayName).tag($0.rawValue) }
                }
                Picker("Model", selection: $store.settings.aiModel) {
                    Text("GPT-OSS 120B — best Egyptian Arabic (recommended)").tag("openai/gpt-oss-120b")
                    Text("GPT-OSS 20B — fastest, rougher Arabic").tag("openai/gpt-oss-20b")
                    Text("Qwen 3.8 27B — preview").tag("qwen/qwen3.8-27b")
                }
                Stepper("At most \(store.settings.aiMaxPerHour) AI lines per hour", value: $store.settings.aiMaxPerHour, in: 1...120)
                Toggle("Fresh ticker phrases every day (\(model.aiFreshCount) now)", isOn: $store.settings.aiFreshPhrases)
            }
            Section("What is sent to Groq") {
                Text("• A short description of what just happened (\"the user's tests passed\", \"the user opened Antigravity\")\n• The time, the name of the app in front, how long you've been coding, the song title if music plays\n• Never screenshots, window titles, notes, alerts, task text or files")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Notes

    private var notes: some View {
        Form {
            Section("Notes file") {
                Text(model.notesPath).font(.caption.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Open") { model.companion?.openNotes() }
                    Button("Reveal in Finder") { model.companion?.revealNotes() }
                    Button("Choose Another File…") { chooseNotesFile() }
                    if store.settings.notesPath != nil {
                        Button("Use Default") { store.settings.notesPath = nil }
                    }
                }
                Text("Edit it in any editor — Aster reloads it automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("What Aster knows") {
                if model.notesSummary.isEmpty { Text("No notes yet.").foregroundStyle(.secondary) }
                ForEach(model.notesSummary, id: \.0) { name, count in
                    LabeledContent(name, value: "\(count)")
                }
                ForEach(model.notesWarnings, id: \.self) { w in
                    Text(w).font(.caption).foregroundStyle(.orange)
                }
            }
            Section("Format cheat sheet") {
                Text("""
                # My Notes            → reminders
                # Funny Sentences     → funny
                # Motivational        → motivational
                # Anything else       → custom
                # React: xcode        → extra lines for a situation
                - Drink water @every 30m
                - Stand-up @at 9:45
                - [ ] Ship it          (check it → Aster celebrates)
                """).font(.caption.monospaced())
            }
        }
        .formStyle(.grouped)
    }

    private func chooseNotesFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .init(filenameExtension: "md")!]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            store.settings.notesPath = url.path
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { model.refresh() }
        }
    }

    // MARK: Diary

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Aster is: \(model.status)").font(.headline)
            Text("Aster's diary — what it said and did recently.").font(.caption).foregroundStyle(.secondary)
            List(model.journal) { entry in
                HStack(alignment: .top) {
                    Text(entry.date.formatted(date: .omitted, time: .standard))
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                    Text(entry.text).font(.callout)
                }
            }
        }
    }
}

private struct TimePicker: View {
    let title: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(title, selection: Binding(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
    }
}
