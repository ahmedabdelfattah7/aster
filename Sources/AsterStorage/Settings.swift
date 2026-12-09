import Combine
import Foundation

/// Where Aster lives.
public enum Home: String, Codable, CaseIterable, Sendable {
    /// Touch Bar if this Mac has one, otherwise on the Dock.
    case auto
    case touchBar
    case dock
    case both

    public var displayName: String {
        switch self {
        case .auto: "Automatic"
        case .touchBar: "Touch Bar"
        case .dock: "On the Dock"
        case .both: "Touch Bar + Dock"
        }
    }
}

/// How the desktop Aster is placed.
public enum FloatingPlacement: String, Codable, CaseIterable, Sendable {
    /// Standing on top of the Dock, walking along it.
    case dock
    /// Anywhere you drag it.
    case free
}

/// Older setting, kept only to migrate existing settings.json files.
public enum FloatingMode: String, Codable, CaseIterable, Sendable {
    /// Only when there's no usable Touch Bar.
    case auto
    case always
    case never
}

/// All user settings. Stored as human-readable JSON at
/// ~/Library/Application Support/Aster/settings.json. Unknown or missing keys
/// fall back to defaults, so the file can be hand-edited safely.
public struct AsterSettings: Codable, Equatable, Sendable {
    // Touch Bar
    public var touchBarEnabled = true
    /// Pop the full Touch Bar stage out when Aster has something to say.
    public var touchBarPopOut = true
    /// Seconds without interaction before an opened stage folds back.
    public var touchBarAutoCollapse: Double = 45
    /// Show an Esc button on the stage (needs Accessibility to send the key).
    public var touchBarEscButton = false
    /// Keep the stage open so alerts and phrases are always visible.
    public var touchBarPinned = false

    /// Where Aster lives: Touch Bar, Dock or both.
    public var home: Home = .auto
    // Floating companion
    public var floatingPlacement: FloatingPlacement = .dock
    /// Where along the Dock Aster stands (0 = left edge, 1 = right edge).
    public var dockPosition: Double = 0.62
    public var floatingMode: FloatingMode = .auto
    public var floatingAlwaysOnTop = true
    /// Points per art pixel (3…7).
    public var floatingScale: Int = 4
    public var floatingX: Double?
    public var floatingY: Double?

    // Behavior
    public var autonomous = true
    /// 0 = calm, 1 = hyperactive.
    public var activityLevel: Double = 0.5
    /// 0 = silent type, 1 = chatterbox.
    public var chattiness: Double = 0.4
    public var remindersEnabled = true
    public var reminderIntervalMinutes: Double = 45
    public var sleepAfterIdleMinutes: Double = 5
    public var quietHoursEnabled = true
    /// Minutes since midnight.
    public var quietStart: Int = 23 * 60
    public var quietEnd: Int = 7 * 60
    public var doNotDisturbUntil: Date?
    /// Go quiet automatically while a meeting app is in front.
    public var meetingMode = true

    // Awareness
    public var awarenessEnabled = true
    public var reactToApps = true
    /// Groove along when Spotify / Apple Music plays.
    public var reactToMusic = true
    public var trackCodingSessions = true
    public var detectTests = true
    public var watchCursor = true
    /// Opt-in: read the active browser tab's host (needs Automation permission).
    public var browserAwareness = false

    // AI (Groq) — the key itself is in the Keychain, never here.
    public var aiEnabled = true
    public var aiModel = "openai/gpt-oss-120b"
    /// "egyptian", "english" or "arabic".
    public var aiLanguage = "egyptian"
    public var aiMaxPerHour = 20
    /// Ask for a fresh batch of ticker phrases once a day.
    public var aiFreshPhrases = true

    // Notes
    /// nil = ~/Library/Application Support/Aster/notes.md
    public var notesPath: String?

    // Shortcuts
    public var hotkeysEnabled = true

    public init() {}

    public var isDoNotDisturb: Bool {
        guard let until = doNotDisturbUntil else { return false }
        return until > Date()
    }

    // Lenient decoding: every key optional.
    private enum CodingKeys: String, CodingKey {
        case touchBarEnabled, touchBarPopOut, touchBarAutoCollapse, touchBarEscButton, touchBarPinned
        case home, floatingPlacement, dockPosition
        case floatingMode, floatingAlwaysOnTop, floatingScale, floatingX, floatingY
        case autonomous, activityLevel, chattiness, remindersEnabled, reminderIntervalMinutes
        case sleepAfterIdleMinutes, quietHoursEnabled, quietStart, quietEnd, doNotDisturbUntil, meetingMode
        case awarenessEnabled, reactToApps, reactToMusic, trackCodingSessions, detectTests, watchCursor, browserAwareness
        case notesPath, hotkeysEnabled
        case aiEnabled, aiModel, aiLanguage, aiMaxPerHour, aiFreshPhrases
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AsterSettings()
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        touchBarEnabled = v(.touchBarEnabled, d.touchBarEnabled)
        touchBarPopOut = v(.touchBarPopOut, d.touchBarPopOut)
        touchBarAutoCollapse = v(.touchBarAutoCollapse, d.touchBarAutoCollapse)
        touchBarEscButton = v(.touchBarEscButton, d.touchBarEscButton)
        touchBarPinned = v(.touchBarPinned, d.touchBarPinned)
        floatingMode = v(.floatingMode, d.floatingMode)
        // Migrate older files: derive `home` from the old switches.
        if let saved = try? c.decodeIfPresent(Home.self, forKey: .home) {
            home = saved
        } else if !touchBarEnabled {
            home = .dock
        } else {
            home = floatingMode == .always ? .both : (floatingMode == .never ? .touchBar : .auto)
        }
        floatingPlacement = v(.floatingPlacement, d.floatingPlacement)
        dockPosition = min(1, max(0, v(.dockPosition, d.dockPosition)))
        floatingAlwaysOnTop = v(.floatingAlwaysOnTop, d.floatingAlwaysOnTop)
        floatingScale = min(7, max(3, v(.floatingScale, d.floatingScale)))
        floatingX = try? c.decodeIfPresent(Double.self, forKey: .floatingX)
        floatingY = try? c.decodeIfPresent(Double.self, forKey: .floatingY)
        autonomous = v(.autonomous, d.autonomous)
        activityLevel = min(1, max(0, v(.activityLevel, d.activityLevel)))
        chattiness = min(1, max(0, v(.chattiness, d.chattiness)))
        remindersEnabled = v(.remindersEnabled, d.remindersEnabled)
        reminderIntervalMinutes = max(1, v(.reminderIntervalMinutes, d.reminderIntervalMinutes))
        sleepAfterIdleMinutes = max(1, v(.sleepAfterIdleMinutes, d.sleepAfterIdleMinutes))
        quietHoursEnabled = v(.quietHoursEnabled, d.quietHoursEnabled)
        quietStart = v(.quietStart, d.quietStart)
        quietEnd = v(.quietEnd, d.quietEnd)
        doNotDisturbUntil = try? c.decodeIfPresent(Date.self, forKey: .doNotDisturbUntil)
        meetingMode = v(.meetingMode, d.meetingMode)
        awarenessEnabled = v(.awarenessEnabled, d.awarenessEnabled)
        reactToApps = v(.reactToApps, d.reactToApps)
        reactToMusic = v(.reactToMusic, d.reactToMusic)
        trackCodingSessions = v(.trackCodingSessions, d.trackCodingSessions)
        detectTests = v(.detectTests, d.detectTests)
        watchCursor = v(.watchCursor, d.watchCursor)
        browserAwareness = v(.browserAwareness, d.browserAwareness)
        notesPath = try? c.decodeIfPresent(String.self, forKey: .notesPath)
        hotkeysEnabled = v(.hotkeysEnabled, d.hotkeysEnabled)
        aiEnabled = v(.aiEnabled, d.aiEnabled)
        aiModel = v(.aiModel, d.aiModel)
        aiLanguage = v(.aiLanguage, d.aiLanguage)
        aiMaxPerHour = min(120, max(1, v(.aiMaxPerHour, d.aiMaxPerHour)))
        aiFreshPhrases = v(.aiFreshPhrases, d.aiFreshPhrases)
    }
}

/// Loads/saves settings and publishes changes (for SwiftUI and the app).
public final class SettingsStore: ObservableObject {
    @Published public var settings: AsterSettings {
        didSet { if settings != oldValue { scheduleSave() } }
    }

    public let url: URL
    private var pendingSave: DispatchWorkItem?

    public init(url: URL = NotesStore.defaultDirectory.appendingPathComponent("settings.json")) {
        self.url = url
        if let data = try? Data(contentsOf: url),
           let decoded = try? Self.decoder.decode(AsterSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AsterSettings()
        }
    }

    public var notesURL: URL {
        if let path = settings.notesPath, !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        }
        return NotesStore.defaultURL
    }

    public func update(_ change: (inout AsterSettings) -> Void) {
        var copy = settings
        change(&copy)
        settings = copy
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    public func saveNow() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try Self.encoder.encode(settings)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("Aster: couldn't save settings: \(error)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
