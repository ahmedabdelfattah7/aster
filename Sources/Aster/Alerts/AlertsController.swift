import AppKit
import AsterAlerts
import AsterCharacter
import AsterStorage
import os

/// Wires the alerts: alerts.json + phrases.json (live-reloaded) → tracker →
/// Touch Bar banner, notification, and the rotating phrase ticker.
/// Everything is local and timer-driven; no network.
final class AlertsController {
    weak var companion: Companion?
    let alertsFile: JSONConfigFile<AlertsConfig>
    private(set) var phrasesFile: JSONConfigFile<PhrasesFile>?
    let tracker: AlertTracker
    private let notifier = AlertNotifier()
    private let stateURL: URL
    private var deck = PhraseDeck()
    private var rng = SeededRandom.fromClock()
    private var lastRotation = Date.distantPast
    private(set) var currentPhrase: String?
    private let log = Logger(subsystem: "dev.aster.companion", category: "alerts")

    init(companion: Companion, directory: URL = NotesStore.defaultDirectory) {
        self.companion = companion
        stateURL = directory.appendingPathComponent("alerts-state.json")
        alertsFile = JSONConfigFile(url: directory.appendingPathComponent("alerts.json")) { Self.bundled("alerts") }
        let state = (try? Data(contentsOf: stateURL)).flatMap { try? Self.decoder.decode(AlertState.self, from: $0) }
        tracker = AlertTracker(config: AlertsConfig(), state: state ?? AlertState())
    }

    var config: AlertsConfig { tracker.schedule.config }
    var top: AlertInstance? { tracker.top }

    func start() {
        alertsFile.onChange = { [weak self] config in self?.configChanged(config) }
        alertsFile.start()
        if alertsFile.value == nil, let error = alertsFile.error { log.error("\(error, privacy: .public)") }
        tracker.onStateChange = { [weak self] state in self?.save(state) }
        notifier.onDone = { [weak self] key in self?.done(key: key) }
        notifier.onOpen = { [weak self] _ in self?.companion?.touchBar?.expand(auto: false) }
        notifier.start()
    }

    private func configChanged(_ config: AlertsConfig) {
        tracker.update(config: config)
        config.warnings.forEach { log.warning("alerts.json: \($0, privacy: .public)") }
        log.info("Loaded \(config.alerts.count) alerts")
        loadPhrases(named: config.phrasesFile)
    }

    private func loadPhrases(named name: String) {
        let expanded = (name as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded)
            : alertsFile.url.deletingLastPathComponent().appendingPathComponent(name)
        guard phrasesFile?.url != url else { return }
        phrasesFile?.stop()
        let file = JSONConfigFile<PhrasesFile>(url: url) { Self.bundled("phrases") }
        file.onChange = { [weak self] _ in self?.lastRotation = .distantPast } // show a fresh one right away
        file.start()
        phrasesFile = file
    }

    // MARK: Ticking (every second, from the companion's brain timer)

    func tick(now: Date) {
        for (inst, index) in tracker.tick(now: now) {
            log.info("Alert \(inst.key, privacy: .public) showing #\(index)")
            notifier.post(inst, showIndex: index)
            companion?.alertShown(inst, showIndex: index)
        }
        companion?.touchBar?.setAlert(top)

        // Between alerts: rotate the encouraging phrases.
        if top == nil, now.timeIntervalSince(lastRotation) >= config.rotatePhrasesEverySeconds {
            lastRotation = now
            let mine = phrasesFile?.value?.phrases.map(\.text) ?? []
            let useAI = (companion?.ai?.isReady ?? false) && (companion?.settings.aiFreshPhrases ?? false)
            let fresh = useAI ? companion?.ai?.freshPhrases ?? [] : []
            currentPhrase = deck.next(from: mine + fresh, using: &rng)
            companion?.touchBar?.setPhrase(currentPhrase)
        }
    }

    func nextPhrase() {
        lastRotation = .distantPast
        tick(now: Date())
    }

    /// Done. `key` nil = the alert currently on the Touch Bar.
    func done(key: String? = nil) {
        guard let key = key ?? top?.key else { return }
        let inst = tracker.dismiss(key: key, now: Date())
        notifier.clear(key: key)
        log.info("Done: \(key, privacy: .public)")
        if let inst { companion?.alertDone(inst) }
        companion?.touchBar?.setAlert(top)
    }

    // MARK: Files

    private func save(_ state: AlertState) {
        guard let data = try? Self.encoder.encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    private static func bundled(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
