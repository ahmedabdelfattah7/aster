import Foundation

/// The contents of `alerts.json`. Every key is optional; bad alerts are
/// skipped (and reported in `warnings`) instead of breaking the whole file.
public struct AlertsConfig: Equatable, Sendable {
    /// Missing = the Mac's timezone.
    public var timezone: TimeZone = .current
    public var repeatEveryMinutes = 15
    public var maxRepeats = 4
    public var showOnTouchBarSeconds: Double = 60
    public var phrasesFile = "phrases.json"
    public var rotatePhrasesEverySeconds: Double = 60
    public var alerts: [AlertSpec] = []
    public var warnings: [String] = []

    public init() {}
}

public struct AlertSpec: Equatable, Sendable {
    public enum Schedule: Equatable, Sendable {
        /// Fixed times of day, in minutes since midnight.
        case times([Int])
        /// Every N minutes from `from` to `to` (inclusive), minutes since midnight.
        case interval(every: Int, from: Int, to: Int)
    }

    public var id: String
    public var label: String
    public var schedule: Schedule
    /// Calendar weekdays: 1 = Sunday … 7 = Saturday.
    public var weekdays: Set<Int>
    public var enabled = true
    public var color: String?
    /// Higher shows first when several alerts are active.
    public var priority = 0
    /// Alerts in the same group never overlap: a newer one replaces an older
    /// undismissed one, and repeats stop before the group's next alert.
    public var group: String
    /// Pressing Done stops this alert for the rest of the day.
    public var doneEndsDay = false
    public var repeatEveryMinutes: Int?
    public var maxRepeats: Int?

    public init(id: String, label: String, schedule: Schedule, weekdays: Set<Int> = Set(1...7), group: String? = nil) {
        self.id = id
        self.label = label
        self.schedule = schedule
        self.weekdays = weekdays
        self.group = group ?? id
    }

    /// Minutes since midnight at which this alert fires on an active day.
    public var minutesOfDay: [Int] {
        switch schedule {
        case .times(let times): return times.sorted()
        case .interval(let every, let from, let to): return Array(stride(from: from, through: to, by: max(1, every)))
        }
    }
}

public struct ConfigError: Error, CustomStringConvertible, Equatable {
    public let description: String
    init(_ description: String) { self.description = description }
}

// MARK: - Decoding

extension AlertsConfig: Decodable {
    private enum Keys: String, CodingKey {
        case timezone, repeatEveryMinutes, maxRepeats, showOnTouchBarSeconds
        case phrasesFile, rotatePhrasesEverySeconds, alerts
    }

    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let tz = try c.decodeIfPresent(String.self, forKey: .timezone) {
            if let zone = TimeZone(identifier: tz) { timezone = zone } else { warnings.append("Unknown timezone \"\(tz)\"") }
        }
        repeatEveryMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .repeatEveryMinutes) ?? repeatEveryMinutes)
        maxRepeats = max(0, try c.decodeIfPresent(Int.self, forKey: .maxRepeats) ?? maxRepeats)
        showOnTouchBarSeconds = max(5, try c.decodeIfPresent(Double.self, forKey: .showOnTouchBarSeconds) ?? showOnTouchBarSeconds)
        phrasesFile = try c.decodeIfPresent(String.self, forKey: .phrasesFile) ?? phrasesFile
        rotatePhrasesEverySeconds = max(5, try c.decodeIfPresent(Double.self, forKey: .rotatePhrasesEverySeconds) ?? rotatePhrasesEverySeconds)

        guard c.contains(.alerts) else { return }
        var list = try c.nestedUnkeyedContainer(forKey: .alerts)
        var ids = Set<String>()
        var index = 0
        while !list.isAtEnd {
            index += 1
            do {
                let alert = try list.decode(AlertSpec.self)
                if ids.insert(alert.id).inserted {
                    alerts.append(alert)
                } else {
                    warnings.append("Alert #\(index): duplicate id \"\(alert.id)\" — skipped")
                }
            } catch {
                _ = try? list.decode(Skip.self) // move past the bad entry
                let reason = (error as? ConfigError)?.description ?? "invalid entry"
                warnings.append("Alert #\(index): \(reason) — skipped")
            }
        }
    }
}

extension AlertSpec: Decodable {
    private enum Keys: String, CodingKey {
        case id, label, time, every, from, to, days, enabled, color, priority, group
        case doneEndsDay, repeatEveryMinutes, maxRepeats
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        guard let label = try? c.decode(String.self, forKey: .label), !label.isEmpty else { throw ConfigError("missing \"label\"") }
        let id = (try? c.decode(String.self, forKey: .id)) ?? label

        let schedule: Schedule
        if let every = try? c.decode(Int.self, forKey: .every) {
            guard every >= 1 else { throw ConfigError("\"every\" must be at least 1 minute") }
            let from = try Self.time(c, .from) ?? 0
            let to = try Self.time(c, .to) ?? 23 * 60 + 59
            guard from <= to else { throw ConfigError("\"from\" must be before \"to\"") }
            schedule = .interval(every: every, from: from, to: to)
        } else if let one = try? c.decode(String.self, forKey: .time) {
            schedule = .times([try Self.parseTime(one)])
        } else if let many = try? c.decode([String].self, forKey: .time), !many.isEmpty {
            schedule = .times(try many.map(Self.parseTime))
        } else {
            throw ConfigError("needs \"time\" or \"every\"")
        }

        var weekdays = Set(1...7)
        if let one = try? c.decode(String.self, forKey: .days) {
            weekdays = try Self.parseDays([one])
        } else if let many = try? c.decode([String].self, forKey: .days) {
            weekdays = try Self.parseDays(many)
        }

        self.init(id: id, label: label, schedule: schedule, weekdays: weekdays,
                  group: try c.decodeIfPresent(String.self, forKey: .group))
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        color = try? c.decode(String.self, forKey: .color)
        priority = (try? c.decode(Int.self, forKey: .priority)) ?? 0
        doneEndsDay = (try? c.decode(Bool.self, forKey: .doneEndsDay)) ?? false
        repeatEveryMinutes = (try? c.decode(Int.self, forKey: .repeatEveryMinutes)).map { max(1, $0) }
        maxRepeats = (try? c.decode(Int.self, forKey: .maxRepeats)).map { max(0, $0) }
    }

    private static func time(_ c: KeyedDecodingContainer<Keys>, _ key: Keys) throws -> Int? {
        guard let raw = try? c.decode(String.self, forKey: key) else { return nil }
        return try parseTime(raw)
    }

    /// "9:50" / "09:50" / "21:50" → minutes since midnight.
    static func parseTime(_ raw: String) throws -> Int {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m) else {
            throw ConfigError("bad time \"\(raw)\" (use HH:mm, 24-hour)")
        }
        return h * 60 + m
    }

    static func parseDays(_ names: [String]) throws -> Set<Int> {
        let table = ["sun": 1, "mon": 2, "tue": 3, "wed": 4, "thu": 5, "fri": 6, "sat": 7]
        var days = Set<Int>()
        for name in names {
            let key = name.trimmingCharacters(in: .whitespaces).lowercased()
            if ["daily", "everyday", "every day", "all"].contains(key) { return Set(1...7) }
            guard let day = table[String(key.prefix(3))] else { throw ConfigError("unknown day \"\(name)\"") }
            days.insert(day)
        }
        guard !days.isEmpty else { throw ConfigError("\"days\" is empty") }
        return days
    }
}

// MARK: - Phrases

public struct Phrase: Equatable, Sendable, Decodable {
    public var text: String
    public var category: String?

    public init(text: String, category: String? = nil) {
        self.text = text
        self.category = category
    }

    private enum Keys: String, CodingKey { case text, category }

    /// Accepts `{"text": "...", "category": "..."}` or a plain string.
    public init(from decoder: Decoder) throws {
        if let plain = try? decoder.singleValueContainer().decode(String.self) {
            self.init(text: plain)
            return
        }
        let c = try decoder.container(keyedBy: Keys.self)
        self.init(text: try c.decode(String.self, forKey: .text), category: try c.decodeIfPresent(String.self, forKey: .category))
    }
}

public struct PhrasesFile: Equatable, Sendable, Decodable {
    public var phrases: [Phrase]

    public init(phrases: [Phrase]) {
        self.phrases = phrases
    }
}

/// Deals phrases like a shuffled deck: every phrase once before any repeats,
/// and never the same one twice in a row.
public struct PhraseDeck: Sendable {
    private var deck: [String] = []
    private var last: String?

    public init() {}

    public mutating func next<G: RandomNumberGenerator>(from phrases: [String], using rng: inout G) -> String? {
        var seen = Set<String>()
        let pool = phrases.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !pool.isEmpty else { return nil }
        deck = deck.filter { seen.contains($0) }
        if deck.isEmpty {
            deck = pool.shuffled(using: &rng)
            if deck.count > 1, deck.first == last { deck.swapAt(0, deck.count - 1) }
        }
        let phrase = deck.removeFirst()
        last = phrase
        return phrase
    }
}
