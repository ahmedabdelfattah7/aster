import AppKit
import AsterAI
import AsterCharacter
import AsterStorage
import Security
import os

/// The Groq API key lives in the macOS Keychain — never in settings.json or
/// the repo.
enum KeyStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "dev.aster.companion.groq",
        kSecAttrAccount as String: "api-key",
    ]

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Replaces the key in place, so a failed save never loses the old one.
    @discardableResult
    static func save(_ key: String) -> Bool {
        let data = Data(key.utf8)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        q[kSecAttrLabel as String] = "Aster — Groq API key"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

/// Optional AI (Groq): fresher, situation-aware lines and a daily batch of
/// new ticker phrases. Off without a key; every failure falls back to the
/// built-in line, so Aster never goes quiet because of the network.
final class AIController {
    weak var companion: Companion?
    private(set) var hasKey = false
    private(set) var lastError: String?
    private(set) var lastLine: String?
    private(set) var freshPhrases: [String] = []
    private(set) var phrasesGenerated: Date?
    private var key: String?
    private var limiter = AIRateLimiter()
    private var refreshing = false
    private let phrasesURL = NotesStore.defaultDirectory.appendingPathComponent("ai-phrases.json")
    private let log = Logger(subsystem: "dev.aster.companion", category: "ai")

    init(companion: Companion) {
        self.companion = companion
    }

    private var settings: AsterSettings? { companion?.settings }

    var isReady: Bool { hasKey && (settings?.aiEnabled ?? false) }

    /// Keychain access can show a macOS "allow access?" prompt (e.g. after a
    /// rebuild) and blocks until it's answered — so it never runs on the main
    /// thread. Aster starts right away; AI joins in once access is allowed.
    private static let keychainQueue = DispatchQueue(label: "dev.aster.keychain", qos: .utility)
    /// The daily phrase batch uses Groq's bigger model: better Egyptian Arabic.
    static let phraseModel = "openai/gpt-oss-120b"

    func start() {
        loadPhrases()
        Self.keychainQueue.async { [weak self] in
            let stored = KeyStore.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.key = stored
                self.hasKey = stored != nil
                self.log.info("AI: \(self.hasKey ? "key in Keychain" : "no key", privacy: .public)")
                self.refreshPhrasesIfStale()
            }
        }
    }

    func saveKey(_ newKey: String, completion: @escaping (Bool) -> Void) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return completion(false) }
        Self.keychainQueue.async { [weak self] in
            let saved = KeyStore.save(trimmed)
            DispatchQueue.main.async {
                guard let self, saved else { return completion(false) }
                self.key = trimmed
                self.hasKey = true
                self.lastError = nil
                self.refreshPhrasesIfStale()
                completion(true)
            }
        }
    }

    func removeKey() {
        key = nil
        hasKey = false
        Self.keychainQueue.async { KeyStore.delete() }
    }

    private func client() -> GroqClient? {
        guard let key, let settings else { return nil }
        return GroqClient(apiKey: key, model: settings.aiModel, timeout: 6)
    }

    private var language: AILanguage { AILanguage(rawValue: settings?.aiLanguage ?? "") ?? .egyptian }

    // MARK: Lines

    /// Rewrites a line Aster is about to say into a fresh one for this exact
    /// situation. `deliver` is called exactly once — with the AI line, or the
    /// original if AI is off, slow (> 4 s) or failing.
    func rewrite(_ speech: Speech, deliver: @escaping (Speech) -> Void) {
        guard isReady, let situation = speech.context, let client = client() else { return deliver(speech) }
        limiter.maxPerHour = settings?.aiMaxPerHour ?? 20
        guard limiter.allow(now: Date()) else { return deliver(speech) }

        var delivered = false
        let finish: (Speech) -> Void = { result in
            guard !delivered else { return }
            delivered = true
            deliver(result)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { finish(speech) }

        let language = language
        let messages = Prompts.reaction(situation: situation, background: background(),
                                        toneExample: speech.toneExample ?? speech.text, language: language)
        Task { @MainActor [weak self] in
            do {
                let raw = try await client.complete(messages, maxTokens: 400, temperature: 0.9)
                guard var line = LineCleaner.line(from: raw) else { return finish(speech) }
                if language == .egyptian && !EgyptianCheck.soundsEgyptian(line) {
                    // Drifted into فصحى or another dialect: ask once more, then give up.
                    self?.log.info("AI: not Egyptian, asking again")
                    let retry = messages + [.assistant(line), .user(Prompts.egyptianRetry)]
                    let again = try await client.complete(retry, maxTokens: 400, temperature: 0.8)
                    guard let fixed = LineCleaner.line(from: again), EgyptianCheck.soundsEgyptian(fixed) else {
                        return finish(speech)
                    }
                    line = fixed
                }
                self?.lastLine = line
                self?.lastError = nil
                self?.log.info("AI line for “\(situation, privacy: .public)”")
                finish(speech.rewritten(line))
            } catch {
                self?.record(error)
                finish(speech)
            }
        }
    }

    /// Light extra context: time, current app kind, coding time. Nothing else.
    private func background() -> [String] {
        var out: [String] = []
        let f = DateFormatter()
        f.dateFormat = "EEEE HH:mm"
        out.append("it's \(f.string(from: Date()))")
        if let app = companion?.activity.frontmost { out.append("app in front: \(app.name)") }
        if let minutes = companion?.activity.codingMinutes, minutes >= 10 { out.append("coding for \(minutes) min") }
        if let music = companion?.engine.nowPlaying, let track = music.track { out.append("listening to \"\(track)\"") }
        return out
    }

    private func record(_ error: Error) {
        let ai = error as? AIError
        lastError = ai?.description ?? error.localizedDescription
        if case .rateLimited(let after) = ai { limiter.backOff(until: Date().addingTimeInterval(after ?? 120)) }
        if case .invalidKey = ai { limiter.backOff(until: Date().addingTimeInterval(600)) }
        log.error("AI: \(self.lastError ?? "", privacy: .public)")
    }

    // MARK: Fresh phrases for the ticker

    private struct PhraseCache: Codable {
        var generated: Date
        var phrases: [String]
    }

    private func loadPhrases() {
        guard let data = try? Data(contentsOf: phrasesURL),
              let cache = try? Self.decoder.decode(PhraseCache.self, from: data) else { return }
        freshPhrases = cache.phrases
        phrasesGenerated = cache.generated
    }

    /// Once a day (or when forced) ask for ~30 new phrases in the style of
    /// your phrases.json. They join the rotation alongside your own.
    func refreshPhrasesIfStale(force: Bool = false, completion: ((Result<Int, Error>) -> Void)? = nil) {
        let stale = phrasesGenerated.map { Date().timeIntervalSince($0) > 86400 } ?? true
        let blocked: AIError?
        if !hasKey { blocked = .noKey }
        else if !(settings?.aiEnabled ?? false) { blocked = .unavailable("AI lines are turned off.") }
        else if !(settings?.aiFreshPhrases ?? true) { blocked = .unavailable("Daily fresh phrases are turned off.") }
        else if refreshing { blocked = .unavailable("Already writing fresh phrases.") }
        else if !(force || stale) { blocked = .unavailable("Today's phrases are still fresh.") }
        else { blocked = nil }
        guard blocked == nil, let client = client() else {
            completion?(.failure(blocked ?? AIError.noKey))
            return
        }
        refreshing = true
        let examples = (companion?.alerts?.phrasesFile?.value?.phrases.map(\.text) ?? []).shuffled()
        let egyptian = language == .egyptian
        let messages = Prompts.phrases(count: egyptian ? 40 : 30, examples: examples, language: language)
        // Once a day, so speed doesn't matter: Egyptian batches get the bigger
        // model, thinking harder, and a second pass by a "Cairo editor".
        let writer = egyptian
            ? GroqClient(apiKey: client.apiKey, model: Self.phraseModel, timeout: 45, reasoningEffort: "medium")
            : client
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.refreshing = false }
            do {
                let raw = try await writer.complete(messages, maxTokens: 4000, temperature: 0.9)
                var phrases = LineCleaner.phrases(from: raw)
                if egyptian {
                    phrases = phrases.filter(EgyptianCheck.soundsEgyptian)
                    let edited = try await writer.complete(Prompts.reviewEgyptian(phrases), maxTokens: 4000, temperature: 0.3)
                    let kept = LineCleaner.phrases(from: edited).filter(EgyptianCheck.soundsEgyptian)
                    if kept.count >= 5 { phrases = Array(kept.prefix(30)) }
                }
                guard phrases.count >= 5 else { throw AIError.badResponse }
                self.freshPhrases = phrases
                self.phrasesGenerated = Date()
                if let data = try? Self.encoder.encode(PhraseCache(generated: Date(), phrases: phrases)) {
                    try? data.write(to: self.phrasesURL, options: .atomic)
                }
                self.log.info("AI: \(phrases.count) fresh phrases")
                completion?(.success(phrases.count))
            } catch {
                self.record(error)
                completion?(.failure(error))
            }
        }
    }

    // MARK: Test

    /// A tiny request so Settings can say "works" or show the error.
    func test(completion: @escaping (String) -> Void) {
        guard let client = client() else { return completion(AIError.noKey.description) }
        let messages = Prompts.reaction(situation: "the user just set up Aster's AI and is testing it",
                                        background: [], toneExample: "Hello! Can you hear me?", language: language)
        Task { @MainActor [weak self] in
            do {
                let raw = try await client.complete(messages, maxTokens: 400)
                let line = LineCleaner.line(from: raw) ?? raw
                self?.lastError = nil
                completion("✓ Works! Aster says: \(line)")
                self?.companion?.interact(.say(line))
            } catch {
                self?.record(error)
                completion("✗ \((error as? AIError)?.description ?? error.localizedDescription)")
            }
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
