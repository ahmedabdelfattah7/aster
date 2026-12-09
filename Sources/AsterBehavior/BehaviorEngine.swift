import AsterAwareness
import AsterCharacter
import AsterStorage
import Foundation

public struct QuietHours: Equatable, Sendable {
    /// Minutes since midnight.
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }

    public func contains(minute: Int) -> Bool {
        guard start != end else { return false }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }
}

public struct BehaviorConfig: Equatable, Sendable {
    public var autonomous = true
    /// 0 calm … 1 hyperactive.
    public var activityLevel = 0.5
    /// 0 silent … 1 chatterbox.
    public var chattiness = 0.4
    public var remindersEnabled = true
    public var reminderInterval: TimeInterval = 45 * 60
    public var quietHours: QuietHours? = QuietHours(start: 23 * 60, end: 7 * 60)
    public var doNotDisturbUntil: Date?
    public var meetingMode = true
    public var reactToApps = true
    public var reactToMusic = true
    public var sleepAfterIdle: TimeInterval = 300

    public init() {}
}

/// Things the user does to Aster directly.
public enum Interaction: Equatable, Sendable {
    case poke
    case pickUp
    case drop(heldSeconds: Double)
    case nextSentence
    case nextReminder
    case setFace(Face)
    case perform(CharacterAction)
    case remindIn(minutes: Double, text: String?)
    case say(String)
    case bugCaught
    case bugEscaped
}

public struct JournalEntry: Sendable, Identifiable {
    public let id = UUID()
    public let date: Date
    public let text: String
}

/// Aster's brain. Decides *what* to do and *when*; the Animator decides *how*.
///
/// Pure logic: give it events, interactions and clock ticks, get back
/// `Directive`s. No timers, no AppKit — so every behavior is unit-testable
/// with a fake clock and a seeded RNG.
///
/// Anti-annoyance rules baked in:
/// • quiet hours, Do Not Disturb and meeting mode silence everything unprompted
/// • unprompted speech has an hourly budget (scales with chattiness) and a
///   minimum gap between bubbles
/// • each reaction has its own cooldown (no "Xcode!" every time you ⌘-Tab)
/// • direct interactions always get an answer
public final class BehaviorEngine {
    public var config: BehaviorConfig {
        didSet {
            if config.activityLevel != oldValue.activityLevel { nextActionAt = Date().addingTimeInterval(actionDelay()) }
            if config.chattiness != oldValue.chattiness { nextChatterAt = Date().addingTimeInterval(chatterDelay()) }
            if config.reminderInterval != oldValue.reminderInterval { nextReminderAt = Date().addingTimeInterval(config.reminderInterval) }
        }
    }

    public var calendar = Calendar.current
    public private(set) var notes = NotesDocument.empty
    public private(set) var journal: [JournalEntry] = []
    public private(set) var isAsleep = false
    public private(set) var mood: Face = .happy
    public private(set) var outfit = Outfit()
    public private(set) var lastSpoken: String?
    public private(set) var nextReminderAt: Date
    /// What's playing, if Spotify / Apple Music told us.
    public var nowPlaying: NowPlaying? { context.music }

    private enum SleepReason { case idle, quiet, system, nap }
    private enum Pending {
        case directive(Directive)
        case sleep(SleepReason)
        case wake
    }

    private struct Context {
        var app: AppInfo?
        var site: SiteKind?
        var testsRunning: Set<String> = []
        var idleSeconds: Double = 0
        var morningCoffeeUntil = Date.distantPast
        var loveUntil = Date.distantPast
        var disappointedUntil = Date.distantPast
        var shades = false
        /// Music currently playing (nil = silence / unknown).
        var music: NowPlaying?
        /// Coded for 2+ hours: he gets sleepy.
        var tired = false
    }

    private var rng: SeededRandom
    private var sleepReason: SleepReason?
    private var nextActionAt: Date
    private var nextChatterAt: Date
    private var itemNext: [String: Date] = [:]
    private var dailyFired: [String: String] = [:]
    private var oneOffs: [(at: Date, text: String)] = []
    private var pending: [(at: Date, what: Pending)] = []
    private var lastSpeechAt = Date.distantPast
    private var unprompted: [Date] = []
    private var cooldowns: [String: Date] = [:]
    private var pokes: [Date] = []
    private var picker = SentencePicker()
    private var context = Context()
    private var wasQuietHours = false
    private var pendingTests: (tool: String, at: Date)?
    private var lastTestReaction = Date.distantPast
    private var faceHoldUntil = Date.distantPast
    /// What the optional AI gets for a line just picked: the situation and an
    /// example of the vibe. The example is always Aster's built-in wording —
    /// the user's notes and task text never leave the Mac.
    private struct Situation {
        let text: String
        let tone: String?
    }
    private var situations: [String: Situation] = [:]

    public init(config: BehaviorConfig = BehaviorConfig(), seed: UInt64? = nil, now: Date = Date()) {
        self.config = config
        self.rng = seed.map { SeededRandom(seed: $0) } ?? .fromClock()
        nextActionAt = now.addingTimeInterval(20)
        nextChatterAt = now.addingTimeInterval(8 * 60)
        nextReminderAt = now.addingTimeInterval(config.reminderInterval)
    }

    // MARK: - Public API

    public func updateNotes(_ document: NotesDocument) {
        notes = document
    }

    /// Hello! Call once at launch.
    public func start(now: Date) -> [Directive] {
        wasQuietHours = isQuietHours(now)
        if wasQuietHours {
            isAsleep = true
            sleepReason = .quiet
            outfit.head = .nightcap
            return [.wear(.nightcap), .sleep]
        }
        var out: [Directive] = [.mood(mood), .perform(.wave)]
        if let text = line(.hello) { out.append(say(text, style: .reaction, now: now)) }
        return out
    }

    public func isQuiet(at now: Date) -> Bool {
        if let dnd = config.doNotDisturbUntil, dnd > now { return true }
        if isQuietHours(now) { return true }
        if config.meetingMode && (context.app?.kind == .meeting || context.site == .meeting) { return true }
        return false
    }

    public func isQuietHours(_ now: Date) -> Bool {
        guard let q = config.quietHours else { return false }
        let c = calendar.dateComponents([.hour, .minute], from: now)
        return q.contains(minute: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// One-line status for menus.
    public func status(now: Date) -> String {
        if isAsleep { return sleepReason == .quiet ? "Sleeping (quiet hours)" : "Napping" }
        if let dnd = config.doNotDisturbUntil, dnd > now { return "Do Not Disturb" }
        if isQuiet(at: now) { return "Being quiet" }
        return "Feeling \(mood.displayName.lowercased())"
    }

    // MARK: - Clock

    public func tick(now: Date, idleSeconds: Double) -> [Directive] {
        context.idleSeconds = idleSeconds
        var out = flushPending(now)

        // Quiet hours transitions.
        let quietHours = isQuietHours(now)
        if quietHours && !wasQuietHours {
            if !isAsleep, let text = line(.goodnight) { out.append(say(text, style: .reaction, now: now)) }
            out.append(.wear(.nightcap))
            outfit.head = .nightcap
            schedule(now.addingTimeInterval(4), .sleep(.quiet))
        } else if !quietHours && wasQuietHours {
            out.append(.remove(.head))
            outfit.head = nil
            if isAsleep && sleepReason == .quiet {
                out += wake()
                out.append(.perform(.stretch))
                if let d = unpromptedSay(line(.goodMorningAfterQuiet), now: now) { out.append(d) }
            }
        }
        wasQuietHours = quietHours

        // Process-based test detection waits a moment for a hook result.
        if let p = pendingTests, now >= p.at {
            pendingTests = nil
            out += reactToTests(.unknown, now: now)
        }

        out += fireTimers(now)
        out += fireReminders(now)
        out += autonomous(now)
        out += refreshLook(now)
        return out
    }

    // MARK: - Awareness events

    public func handle(_ event: AwarenessEvent, now: Date) -> [Directive] {
        var out: [Directive] = []
        switch event {
        case .appActivated(let app):
            context.app = app
            context.site = nil
            if app.kind == .terminal { context.shades = rng.chance(0.35) }
            if app.kind == .claude { context.loveUntil = now.addingTimeInterval(20) }
            guard config.reactToApps, !isAsleep, let trigger = Self.trigger(for: app) else { break }
            let special = AppCatalog.special(app.bundleID)
            if cooldownReady("app:\(trigger.rawValue)", now: now, minutes: special == nil ? 20 : 10) {
                if special == .antigravity && !isQuiet(at: now) { out.append(.perform(.levitate)) }
                switch app.kind {
                case .claude: out.append(.burst(.sparkles))
                case .simulator: out.append(.flash(.surprised, seconds: 1.5))
                case .music where !isQuiet(at: now): out.append(.perform(.dance))
                case .xcode, .vscode, .androidStudio, .jetbrains, .aiEditor: out.append(.perform(.nod))
                default: break
                }
                if special != nil || rng.chance(0.35 + 0.5 * config.chattiness),
                   let d = unpromptedSay(line(trigger, ["app": app.name]), now: now) {
                    out.append(d)
                }
            }

        case .appLaunched(let app):
            // Opening Claude or Antigravity always gets a proper hello.
            guard config.reactToApps, let special = AppCatalog.special(app.bundleID),
                  !(isAsleep && sleepReason == .quiet) else { break }
            if isAsleep { out += wake() }
            let quiet = isQuiet(at: now)
            switch special {
            case .claude:
                context.loveUntil = now.addingTimeInterval(20)
                out += [.flash(.love, seconds: 3), .burst(.sparkles)]
                if !quiet { out.append(.perform(.wave)) }
            case .antigravity:
                out.append(.flash(.happy, seconds: 3))
                if !quiet { out.append(.perform(.levitate)) }
            }
            // The activation that follows a launch shouldn't say hello twice.
            if let trigger = Self.trigger(for: app) {
                cooldowns["app:\(trigger.rawValue)"] = now.addingTimeInterval(10 * 60)
            }
            if !quiet, let text = line(special == .claude ? .claudeOpened : .antigravityOpened) {
                out.append(say(text, style: .reaction, now: now))
            }

        case .music(let playing):
            out += handleMusic(playing, now: now)

        case .rapidSwitching:
            guard !isAsleep, !isQuiet(at: now) else { break }
            out.append(.flash(.dizzy, seconds: 2.5))
            out.append(.perform(.spin))
            if let d = unpromptedSay(line(.rapidSwitch), now: now) { out.append(d) }

        case .userIdle(let seconds):
            context.idleSeconds = seconds
            if seconds >= config.sleepAfterIdle {
                if !isAsleep {
                    if let d = unpromptedSay(line(.idle), now: now) { out.append(d) }
                    out.append(.perform(.yawn))
                    schedule(now.addingTimeInterval(2.4), .sleep(.idle))
                }
            } else if !isAsleep && !isQuiet(at: now) {
                out.append(.perform(.lookAround))
            }

        case .userReturned(let after):
            context.idleSeconds = 0
            if after >= 600 { context.tired = false } // a real break wakes him up
            pending.removeAll { if case .sleep(.idle) = $0.what { return true } else { return false } }
            if isAsleep && sleepReason == .idle {
                out += wake()
                out.append(.perform(.stretch))
                if after >= 180, let d = unpromptedSay(line(.back), now: now) { out.append(d) }
            }

        case .codingMilestone(let minutes):
            if minutes >= 120 { context.tired = true }
            guard !isQuiet(at: now) else { break }
            let text = line(.longSession, ["duration": Self.formatDuration(minutes: minutes)])
            if minutes >= 240 {
                out.append(.perform(.yawn))
                if let text { out.append(say(text, style: .reminder, now: now)) }
                schedule(now.addingTimeInterval(5), .sleep(.nap))
                schedule(now.addingTimeInterval(30), .wake)
                schedule(now.addingTimeInterval(30.5), .directive(.perform(.stretch)))
            } else {
                out.append(.flash(minutes >= 180 ? .nervous : .thinking, seconds: 4))
                if let text { out.append(say(text, style: .reminder, now: now)) }
            }

        case .codingStopped(let minutes):
            context.tired = false
            guard !isAsleep else { break }
            out.append(.perform(.stretch))
            if let d = unpromptedSay(line(.stoppedCoding, ["duration": Self.formatDuration(minutes: minutes)]), now: now) {
                out.append(d)
            }

        case .testsStarted(let tool):
            context.testsRunning.insert(tool)
            guard !isAsleep else { break }
            out.append(.burst(.sweat))
            if cooldownReady("tests-started", now: now, minutes: 5), let d = unpromptedSay(line(.testsStarted, ["tool": tool]), now: now) {
                out.append(d)
            }

        case .testsFinished(let tool, let outcome):
            context.testsRunning.remove(tool)
            if outcome == .unknown {
                if pendingTests == nil && now.timeIntervalSince(lastTestReaction) > 20 {
                    pendingTests = (tool, now.addingTimeInterval(4))
                }
            } else {
                pendingTests = nil
                out += reactToTests(outcome, now: now)
            }

        case .buildFinished(let success):
            guard !isAsleep else { break }
            if success {
                out.append(.perform(.hop))
                if let d = unpromptedSay(line(.buildPassed), now: now) { out.append(d) }
            } else {
                out.append(.perform(.facepalm))
                out.append(.flash(.annoyed, seconds: 3))
                if let d = unpromptedSay(line(.buildFailed), now: now) { out.append(d) }
            }

        case .committed:
            guard !isAsleep else { break }
            out.append(.perform(.hop))
            if let d = unpromptedSay(line(.commit), now: now) { out.append(d) }

        case .taskCompleted(let task):
            if isAsleep { out += wake() }
            out.append(.perform(.celebrate))
            if !isQuiet(at: now), let text = line(.taskDone, ["task": task.trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))]) {
                out.append(say(text, style: .reaction, now: now))
            }

        case .browsing(let site, _):
            guard site != context.site else { break }
            context.site = site
            guard config.reactToApps, !isAsleep, let trigger = Self.trigger(for: site) else { break }
            if site == .youtube || site == .social || site == .video {
                context.disappointedUntil = now.addingTimeInterval(150)
            }
            if site == .claude { context.loveUntil = now.addingTimeInterval(20) }
            if cooldownReady("site:\(trigger.rawValue)", now: now, minutes: 15) {
                if site == .youtube || site == .social { out.append(.flash(.disappointed, seconds: 3)) }
                if let d = unpromptedSay(line(trigger), now: now) { out.append(d) }
            }

        case .moment(let moment):
            guard !isAsleep else { break }
            switch moment {
            case .morning:
                context.morningCoffeeUntil = now.addingTimeInterval(15 * 60)
                out.append(.perform(.wave))
                if let d = unpromptedSay(line(.morning), now: now) { out.append(d) }
            case .lunch:
                if let d = unpromptedSay(line(.lunch), now: now) { out.append(d) }
            case .lateNight:
                out.append(.perform(.yawn))
                if let d = unpromptedSay(line(.lateNight), now: now) { out.append(d) }
            case .fridayAfternoon:
                if let d = unpromptedSay(line(.friday), now: now) { out.append(d) }
            }

        case .systemWillSleep:
            isAsleep = true
            sleepReason = .system
            out.append(.sleep)

        case .systemDidWake:
            if isAsleep && sleepReason == .system && !isQuietHours(now) {
                out += wake()
                out.append(.perform(.stretch))
                if let d = unpromptedSay(line(.systemWake), now: now) { out.append(d) }
            } else if sleepReason == .system {
                sleepReason = .quiet
            }
        }
        out += refreshLook(now)
        return out
    }

    // MARK: - Music

    private func handleMusic(_ playing: NowPlaying, now: Date) -> [Directive] {
        guard config.reactToMusic else { return [] }
        var out: [Directive] = []
        var values = ["player": playing.player.displayName]
        if let track = playing.track { values["track"] = track }
        if let artist = playing.artist { values["artist"] = artist }

        if playing.isPlaying {
            let started = context.music == nil
            let changed = !started && (context.music?.track != playing.track || context.music?.player != playing.player)
            context.music = playing
            if started { out.append(.groove(true)) }
            guard !isAsleep else { return out }
            if started {
                if !isQuiet(at: now) && cooldownReady("music-start", now: now, minutes: 10) {
                    out.append(.perform(.dance))
                    if let d = unpromptedSay(line(.musicStarted, values), now: now) { out.append(d) }
                } else {
                    out.append(.burst(.notes))
                }
                log("🎧 \(playing.player.displayName) playing", now)
            } else if changed {
                out.append(.burst(.notes))
                if rng.chance(0.5), cooldownReady("music-track", now: now, minutes: 6),
                   let d = unpromptedSay(line(.musicTrack, values), now: now) {
                    out.append(d)
                }
            }
        } else if let current = context.music, current.player == playing.player {
            context.music = nil
            out.append(.groove(false))
            if !isAsleep, rng.chance(0.35), cooldownReady("music-stop", now: now, minutes: 15),
               let d = unpromptedSay(line(.musicStopped), now: now) {
                out.append(d)
            }
        }
        return out
    }

    // MARK: - Interactions (always answered)

    public func interact(_ interaction: Interaction, now: Date) -> [Directive] {
        var out: [Directive] = []
        // Let the user's interaction play out before doing anything spontaneous.
        nextActionAt = max(nextActionAt, now.addingTimeInterval(10))

        switch interaction {
        case .poke:
            if isAsleep {
                let reason = sleepReason
                out += wake()
                out.append(.flash(.surprised, seconds: 1.2))
                if let text = line(.woken) { out.append(say(text, style: .reply, now: now)) }
                if reason == .quiet { schedule(now.addingTimeInterval(25), .sleep(.quiet)) }
                pokes = []
                break
            }
            pokes = pokes.filter { now.timeIntervalSince($0) < 8 } + [now]
            switch pokes.count {
            case 1:
                out.append(.flash(.happy, seconds: 2))
                out.append(say(randomSentence(now), style: .reply, now: now))
            case 2:
                out.append(.flash(.laughing, seconds: 1.5))
                if let text = line(.poke) { out.append(say(text, style: .reply, now: now)) }
            case 3...4:
                out.append(.flash(.annoyed, seconds: 2))
                if let text = line(.pokeSpam) { out.append(say(text, style: .reply, now: now)) }
            case 5...6:
                out.append(.flash(.annoyed, seconds: 3))
                out.append(.perform(.shiver))
                if let text = line(.pokeSpam) { out.append(say(text, style: .reply, now: now)) }
            default:
                out.append(.perform(.faint))
                out.append(.flash(.dizzy, seconds: 4))
                if let text = line(.pokeOverload) { out.append(say(text, style: .reply, now: now)) }
                pokes = []
            }

        case .pickUp:
            out += wakeForInteraction(now)
            if let text = line(.pickedUp) { out.append(say(text, style: .reply, now: now)) }

        case .drop(let held):
            if held > 4 { out.append(.flash(.dizzy, seconds: 1.5)) }
            if held > 0.8, let text = line(.dropped) { out.append(say(text, style: .reply, now: now)) }

        case .nextSentence:
            out += wakeForInteraction(now)
            out.append(say(randomSentence(now), style: .reply, now: now))

        case .nextReminder:
            out += wakeForInteraction(now)
            if let item = pickReminder(now) {
                out.append(.perform(.wave))
                out.append(say(item.text, style: .reminder, now: now))
            } else if let text = line(.noReminders) {
                out.append(.perform(.headShake))
                out.append(say(text, style: .reply, now: now))
            }

        case .setFace(let face):
            if face == .sleeping {
                isAsleep = true
                sleepReason = .nap
                out.append(.sleep)
                schedule(now.addingTimeInterval(15), .wake)
            } else {
                out += wakeForInteraction(now)
                faceHoldUntil = now.addingTimeInterval(10)
                out.append(.flash(face, seconds: 10))
            }

        case .perform(let action):
            out += wakeForInteraction(now)
            out.append(.perform(action))

        case .remindIn(let minutes, let text):
            let message = text.map { "⏰ \($0)" } ?? "⏰ Time's up! (\(Int(minutes)) min)"
            oneOffs.append((now.addingTimeInterval(minutes * 60), message))
            out.append(.perform(.nod))
            if let ack = line(.timerSet, ["minutes": "\(Int(minutes))"]) { out.append(say(ack, style: .reply, now: now)) }

        case .say(let text):
            out += wakeForInteraction(now)
            out.append(say(text, style: .reply, now: now))

        case .bugCaught:
            if let d = unpromptedSay(line(.bugCaught), now: now) { out.append(d) }

        case .bugEscaped:
            if let d = unpromptedSay(line(.bugEscaped), now: now) { out.append(d) }
        }
        return out
    }

    // MARK: - Speech

    private var speechBudgetPerHour: Int { 3 + Int((config.chattiness * 9).rounded()) }

    public func canSpeakUnprompted(_ now: Date) -> Bool {
        guard !isQuiet(at: now), !isAsleep else { return false }
        guard now.timeIntervalSince(lastSpeechAt) >= 75 else { return false }
        unprompted.removeAll { now.timeIntervalSince($0) > 3600 }
        return unprompted.count < speechBudgetPerHour
    }

    private func unpromptedSay(_ text: String?, style: SpeechStyle = .reaction, now: Date) -> Directive? {
        guard let text, canSpeakUnprompted(now) else { return nil }
        unprompted.append(now)
        return say(text, style: style, now: now)
    }

    private func say(_ text: String, style: SpeechStyle, now: Date) -> Directive {
        lastSpeechAt = now
        lastSpoken = text
        log("💬 \(text)", now)
        let situation = situations.removeValue(forKey: text)
        situations.removeAll()
        return .say(Speech(text, style: style, context: situation?.text, toneExample: situation?.tone))
    }

    /// A line for a situation: built-in lines plus the user's `# React:` lines,
    /// without repeating recent ones.
    func line(_ trigger: Trigger, _ values: [String: String] = [:]) -> String? {
        let all = Lines.pool(for: trigger) + notes.reactionLines(for: trigger.rawValue)
        // Skip lines that need a value we don't have (e.g. {track} for radio).
        let complete = all.filter { Self.placeholders(in: $0).allSatisfy { values[$0] != nil } }
        let pool = complete.isEmpty ? all : complete
        guard !pool.isEmpty else { return nil }
        let ids = pool.map { "line:\(trigger.rawValue)|\($0)" }
        guard let id = picker.pick(from: ids, now: Date(), using: &rng),
              let text = id.split(separator: "|", maxSplits: 1).last else { return nil }
        let filled = Lines.fill(String(text), values)
        // Task lines name the task, so they stay local. Any other line can be
        // freshened up by the AI; for the user's own `# React:` lines it gets
        // one of Aster's built-in lines as the example instead of their words.
        if values["task"] == nil, let situation = Self.situation(trigger, values) {
            let builtIn = Lines.pool(for: trigger).contains(String(text))
            situations[filled] = Situation(text: situation, tone: builtIn ? nil : Self.builtInExample(trigger, values))
        }
        return filled
    }

    /// What happened, in plain English, for the AI. nil = keep the built-in
    /// line (quick replies like "Boop." stay instant). Never includes notes,
    /// alerts or task text.
    static func situation(_ trigger: Trigger, _ v: [String: String]) -> String? {
        let app = v["app"].map { " (\($0))" } ?? ""
        switch trigger {
        case .xcode: return "the user switched to Xcode"
        case .vscode: return "the user switched to VS Code"
        case .androidStudio: return "the user switched to Android Studio"
        case .jetbrains, .cursor, .editor: return "the user switched to a code editor\(app)"
        case .antigravity: return "the user switched back to Antigravity, Google's AI coding IDE"
        case .antigravityOpened: return "the user just opened Antigravity, Google's AI coding IDE (gravity puns welcome)"
        case .claude: return "the user switched to the Claude app, which Aster calls family"
        case .claudeOpened: return "the user just opened the Claude app, Aster's big sibling"
        case .terminal: return "the user switched to the terminal"
        case .simulator: return "the user opened the iOS Simulator"
        case .chat: return "the user switched to a chat app\(app)"
        case .meeting: return "the user opened a meeting app"
        case .music: return "the user switched to a music app"
        case .video: return "the user is watching something in a video app"
        case .design: return "the user opened a design app"
        case .mail: return "the user opened email"
        case .finder: return "the user is looking through files"
        case .notesApp: return "the user opened a notes app"
        case .youtube: return "the user opened YouTube instead of working"
        case .social: return "the user opened social media"
        case .stackOverflow: return "the user is reading Stack Overflow"
        case .github: return "the user is on GitHub"
        case .docs: return "the user is reading documentation"
        case .idle: return "the user has been away for a while and Aster is dozing off"
        case .back: return "the user just came back after being away"
        case .bored: return "nothing is happening and Aster is bored"
        case .longSession: return "the user has been coding non-stop for \(v["duration"] ?? "hours"); nudge them to take a short break"
        case .stoppedCoding: return "the user just finished a \(v["duration"] ?? "long") coding session"
        case .rapidSwitch: return "the user is switching between apps really fast"
        case .testsStarted: return "the user started running tests (\(v["tool"] ?? "tests"))"
        case .testsPassed: return "the user's tests passed"
        case .testsFailed: return "the user's tests failed"
        case .testsDone: return "the user's tests finished, result unknown"
        case .buildPassed: return "the user's build succeeded"
        case .buildFailed: return "the user's build failed"
        case .commit: return "the user just made a git commit"
        case .taskDone: return "the user just checked off a task on their to-do list"
        case .hello: return "Aster just woke up on the Touch Bar"
        case .morning: return "it's morning and the user just started working"
        case .lunch: return "it's lunch time"
        case .lateNight: return "it's late at night and the user is still coding"
        case .friday: return "it's Friday afternoon"
        case .quip: return "Aster is making random small talk"
        case .poke: return "the user poked Aster again"
        case .pokeSpam: return "the user keeps poking Aster over and over"
        case .pokeOverload: return "the user poked Aster so many times that he fainted"
        case .woken: return "the user poked Aster awake from a nap"
        case .pickedUp: return "the user picked Aster up and is carrying him around"
        case .dropped: return "the user just dropped Aster after carrying him around"
        case .musicStarted:
            return "music started on \(v["player"] ?? "a music app")" + Self.song(v)
        case .musicTrack:
            return "a new song started" + Self.song(v)
        case .musicStopped: return "the user paused the music"
        default: return nil
        }
    }

    private static func song(_ v: [String: String]) -> String {
        switch (v["track"], v["artist"]) {
        case let (t?, a?): return ": \"\(t)\" by \(a)"
        case let (t?, nil): return ": \"\(t)\""
        case let (nil, a?): return ", artist \(a)"
        default: return ""
        }
    }

    static func placeholders(in line: String) -> [String] {
        var names: [String] = []
        var rest = Substring(line)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            names.append(String(rest[rest.index(after: open)..<close]))
            rest = rest[rest.index(after: close)...]
        }
        return names
    }

    private func randomSentence(_ now: Date) -> String {
        let items = notes.sayable
        var ids = items.map(\.id)
        if items.count < 4 { ids += Lines.pool(for: .quip).map { "line:quip|\($0)" } }
        guard let id = picker.pick(from: ids, now: now, using: &rng) else { return "…" }
        let situation = "the user tapped Aster, so he says something off the cuff"
        if let item = items.first(where: { $0.id == id }) {
            offerSmallTalk(item, situation: situation)
            return item.text
        }
        let quip = String(id.split(separator: "|", maxSplits: 1).last ?? "…")
        situations[quip] = Situation(text: situation, tone: nil)
        return quip
    }

    private func chatterLine(_ now: Date) -> String? {
        let userLines = notes.sayable.filter { $0.category != .reminder && !$0.isScheduled }
        if context.idleSeconds > 90, rng.chance(0.5) { return line(.bored) }
        if !userLines.isEmpty && rng.chance(0.7) {
            guard let id = picker.pick(from: userLines.map(\.id), now: now, using: &rng),
                  let item = userLines.first(where: { $0.id == id }) else { return nil }
            offerSmallTalk(item, situation: "Aster is making relaxed small talk while the user works")
            return item.text
        }
        return line(.quip)
    }

    /// The user's funny and motivational sentences can get fresh AI wording
    /// too. Only the situation goes out, with a built-in quip as the example;
    /// reminders, tasks and custom sections are always said as written.
    private func offerSmallTalk(_ item: NoteItem, situation: String) {
        guard item.category == .funny || item.category == .motivational, !item.isTask, !item.isScheduled else { return }
        situations[item.text] = Situation(text: situation, tone: Self.builtInExample(.quip, [:]))
    }

    /// One of Aster's own lines for a situation, filled in — safe to show the AI.
    static func builtInExample(_ trigger: Trigger, _ values: [String: String]) -> String {
        let usable = Lines.pool(for: trigger).filter { placeholders(in: $0).allSatisfy { values[$0] != nil } }
        let template = usable.first ?? Lines.pool(for: .quip).first ?? "Not bad."
        return Lines.fill(template, values)
    }

    private func pickReminder(_ now: Date) -> NoteItem? {
        var items = notes.rotatingReminders
        if items.isEmpty { items = notes.items(in: .reminder) }
        guard let id = picker.pick(from: items.map(\.id), now: now, using: &rng) else { return nil }
        return items.first { $0.id == id }
    }

    // MARK: - Reminders & timers

    private func fireTimers(_ now: Date) -> [Directive] {
        guard let index = oneOffs.firstIndex(where: { $0.at <= now }) else { return [] }
        let timer = oneOffs.remove(at: index)
        var out: [Directive] = []
        if isAsleep { out += wake() }
        out.append(.perform(.wave))
        out.append(say(timer.text, style: .reminder, now: now))
        return out
    }

    private func fireReminders(_ now: Date) -> [Directive] {
        guard config.remindersEnabled, !isQuiet(at: now), !isAsleep else { return [] }
        // Don't talk over the previous bubble.
        guard now.timeIntervalSince(lastSpeechAt) >= 20 else { return [] }

        // 1. Daily `@at` items.
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
        for item in notes.scheduled {
            for t in item.dailyAt where minute >= t && minute < t + 10 {
                let key = "\(item.id)@\(t)"
                if dailyFired[key] != day {
                    dailyFired[key] = day
                    return [.perform(.wave), say(item.text, style: .reminder, now: now)]
                }
            }
        }

        // 2. `@every` items, each on its own clock.
        for item in notes.scheduled {
            guard let interval = item.interval else { continue }
            guard let next = itemNext[item.id] else {
                itemNext[item.id] = now.addingTimeInterval(interval)
                continue
            }
            if now >= next {
                itemNext[item.id] = now.addingTimeInterval(interval)
                return [.perform(.wave), say(item.text, style: .reminder, now: now)]
            }
        }

        // 3. The rotating reminders on the global interval.
        guard now >= nextReminderAt else { return [] }
        nextReminderAt = now.addingTimeInterval(config.reminderInterval)
        guard let item = pickReminder(now), !notes.rotatingReminders.isEmpty else { return [] }
        return [.perform(.wave), say(item.text, style: .reminder, now: now)]
    }

    // MARK: - Autonomous behavior

    private func actionDelay() -> TimeInterval {
        let mean = 25 + (1 - config.activityLevel) * 150
        return min(600, max(12, rng.exponential(mean: mean)))
    }

    private func chatterDelay() -> TimeInterval {
        let mean = (40 - 34 * config.chattiness) * 60
        return min(90 * 60, max(4 * 60, rng.exponential(mean: mean)))
    }

    private func autonomous(_ now: Date) -> [Directive] {
        guard config.autonomous else { return [] }
        var out: [Directive] = []
        if now >= nextActionAt {
            nextActionAt = now.addingTimeInterval(actionDelay())
            if isAsleep {
                if rng.chance(0.08), let d = unpromptedSay(line(.sleepTalk), now: now) { out.append(d) }
            } else if let action = chooseAction(now) {
                out.append(.perform(action))
            }
        }
        if now >= nextChatterAt {
            nextChatterAt = now.addingTimeInterval(chatterDelay())
            if config.chattiness > 0.01, !isAsleep, let d = unpromptedSay(chatterLine(now), style: .chatter, now: now) {
                out.append(d)
            }
        }
        return out
    }

    func chooseAction(_ now: Date) -> CharacterAction? {
        let quiet = isQuiet(at: now)
        let kind = context.app?.kind
        let bored = context.idleSeconds > 90
        let working = (kind?.isCoding ?? false) && context.idleSeconds < 60
        let late = (calendar.component(.hour, from: now) >= 22)

        var weights: [(CharacterAction, Double)]
        if quiet {
            weights = [(.lookAround, 3), (.twinkle, 2), (.nod, 1), (.phone, 1)]
        } else if working {
            weights = [(.lookAround, 4), (.twinkle, 3), (.nod, 2), (.hop, 1), (.wander, 1), (.stretch, 0.5),
                       (.yawn, late ? 1.5 : 0.3), (.chaseBug, 0.4), (.sneeze, 0.3), (.wave, 0.4), (.peekaboo, 0.2), (.dance, 0.2),
                       (.sideEye, 1.5), (.phone, 0.6)]
        } else if bored {
            weights = [(.yawn, 2), (.lookAround, 3), (.wander, 2), (.chaseBug, 1.2), (.stretch, 1), (.peekaboo, 0.6), (.twinkle, 1),
                       (.phone, 2.5), (.sideEye, 0.6)]
        } else {
            weights = [(.lookAround, 4), (.twinkle, 2), (.hop, 2), (.wander, 3), (.dance, kind == .music ? 3 : 0.8),
                       (.stretch, 1), (.yawn, late ? 1.5 : 0.6), (.sneeze, 0.6), (.peekaboo, 0.7), (.chaseBug, 1),
                       (.wave, 0.8), (.spin, 0.5), (.shiver, 0.2), (.phone, 1.5), (.sideEye, 1)]
        }
        return rng.weighted(weights)
    }

    // MARK: - Mood & outfit from context

    private func contextLook(_ now: Date) -> (Face, Outfit) {
        var o = Outfit()
        var face: Face = .happy
        if isAsleep && sleepReason == .quiet { o.head = .nightcap }
        if config.reactToApps {
            switch context.app?.kind {
            case .xcode, .vscode, .jetbrains, .aiEditor, .otherEditor:
                o.eyes = .glasses; o.hands = .laptop; face = .working
            case .androidStudio:
                o.eyes = .glasses; o.hands = .coffee; face = .working
            case .terminal:
                face = .serious
                if context.shades { o.eyes = .shades }
            case .simulator:
                o.eyes = .glasses; face = .happy
            case .apiTool, .design, .notes:
                face = .thinking
            case .browser:
                switch context.site {
                case .youtube, .social, .video: face = now < context.disappointedUntil ? .disappointed : .bored
                case .stackOverflow: face = .thinking; o.eyes = .glasses
                case .docs: face = .thinking; o.eyes = .glasses
                case .github: face = .working
                case .claude: face = .love
                case .meeting: o.head = .headphones; face = .neutral
                default: face = .neutral
                }
            case .chat: face = .happy
            case .meeting: o.head = .headphones; face = .neutral
            case .music: o.head = .headphones; face = .happy
            case .video: face = .happy
            case .mail, .office: face = .bored
            case .claude: face = now < context.loveUntil ? .love : .happy
            case .finder, .system, .other, .none: face = .happy
            }
        }
        if context.tired && [.working, .happy, .neutral, .serious, .thinking].contains(face) { face = .sleepy }
        if config.reactToMusic && context.music != nil {
            if o.head == nil { o.head = .headphones }
            if face == .neutral { face = .happy }
        }
        if !context.testsRunning.isEmpty { face = .nervous }
        if context.idleSeconds > 90 && !isAsleep {
            face = .bored
            if o.hands == .laptop { o.hands = nil }
        }
        if now < context.morningCoffeeUntil && o.hands == nil { o.hands = .coffee }
        if isAsleep && sleepReason == .quiet { o.head = .nightcap }
        return (face, o)
    }

    private func refreshLook(_ now: Date) -> [Directive] {
        let (face, target) = contextLook(now)
        var out: [Directive] = []
        if face != mood && now >= faceHoldUntil {
            mood = face
            out.append(.mood(face))
        }
        for slot in AccessorySlot.allCases where outfit[slot] != target[slot] {
            if let accessory = target[slot] { out.append(.wear(accessory)) } else { out.append(.remove(slot)) }
        }
        outfit = target
        return out
    }

    // MARK: - Tests

    private func reactToTests(_ outcome: TestOutcome, now: Date) -> [Directive] {
        guard now.timeIntervalSince(lastTestReaction) > 15 else { return [] }
        lastTestReaction = now
        var out: [Directive] = []
        if isAsleep { out += wake() }
        switch outcome {
        case .passed:
            out.append(.flash(.happy, seconds: 6)) // the smirk, after the finger guns
            out.append(.perform(.celebrate))
            if !isQuiet(at: now), let text = line(.testsPassed) { out.append(say(text, style: .reaction, now: now)) }
        case .failed:
            out.append(.perform(.facepalm))
            out.append(.flash(.annoyed, seconds: 4))
            if !isQuiet(at: now), let text = line(.testsFailed) { out.append(say(text, style: .reaction, now: now)) }
        case .unknown:
            out.append(.perform(.headShake))
            if let d = unpromptedSay(line(.testsDone), now: now) { out.append(d) }
        }
        log("🧪 tests \(outcome.rawValue)", now)
        return out
    }

    // MARK: - Sleep / pending

    /// You touched Aster while it slept. During quiet hours it dozes off
    /// again 25 s later.
    private func wakeForInteraction(_ now: Date) -> [Directive] {
        guard isAsleep else { return [] }
        let reason = sleepReason
        let out = wake()
        if reason == .quiet { schedule(now.addingTimeInterval(25), .sleep(.quiet)) }
        return out
    }

    private func wake() -> [Directive] {
        isAsleep = false
        sleepReason = nil
        pending.removeAll { if case .sleep = $0.what { return true } else { return false } }
        var out: [Directive] = [.wake]
        if outfit.head == .nightcap {
            outfit.head = nil
            out.append(.remove(.head))
        }
        return out
    }

    private func schedule(_ at: Date, _ what: Pending) {
        pending.append((at, what))
        pending.sort { $0.at < $1.at }
    }

    private func flushPending(_ now: Date) -> [Directive] {
        var out: [Directive] = []
        while let first = pending.first, first.at <= now {
            pending.removeFirst()
            switch first.what {
            case .directive(let d):
                out.append(d)
            case .sleep(let reason):
                if reason == .quiet && !isQuietHours(now) { continue }
                if reason == .idle && context.idleSeconds < 60 { continue }
                isAsleep = true
                sleepReason = reason
                out.append(.sleep)
                log("💤 asleep (\(reason))", now)
            case .wake:
                if isAsleep && sleepReason == .nap {
                    out += wake()
                }
            }
        }
        return out
    }

    // MARK: - Helpers

    private func cooldownReady(_ key: String, now: Date, minutes: Double) -> Bool {
        if let until = cooldowns[key], until > now { return false }
        cooldowns[key] = now.addingTimeInterval(minutes * 60)
        return true
    }

    private func log(_ text: String, _ now: Date) {
        journal.append(JournalEntry(date: now, text: text))
        if journal.count > 80 { journal.removeFirst(journal.count - 80) }
    }

    public static func formatDuration(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        let hours = h == 1 ? "1 hour" : "\(h) hours"
        return m == 0 ? hours : "\(hours) \(m) min"
    }

    static func trigger(for app: AppInfo) -> Trigger? {
        switch AppCatalog.special(app.bundleID) {
        case .claude: return .claude
        case .antigravity: return .antigravity
        case nil: return trigger(for: app.kind)
        }
    }

    static func trigger(for kind: AppKind) -> Trigger? {
        switch kind {
        case .xcode: .xcode
        case .vscode: .vscode
        case .androidStudio: .androidStudio
        case .jetbrains: .jetbrains
        case .aiEditor: .cursor
        case .otherEditor: .editor
        case .terminal: .terminal
        case .simulator: .simulator
        case .claude: .claude
        case .chat: .chat
        case .meeting: .meeting
        case .music: .music
        case .video: .video
        case .design: .design
        case .mail: .mail
        case .notes: .notesApp
        case .finder: .finder
        case .apiTool: .editor
        case .browser, .office, .system, .other: nil
        }
    }

    static func trigger(for site: SiteKind) -> Trigger? {
        switch site {
        case .youtube: .youtube
        case .video: .video
        case .social: .social
        case .stackOverflow: .stackOverflow
        case .github: .github
        case .docs: .docs
        case .claude: .claude
        case .meeting: .meeting
        case .other: nil
        }
    }
}
