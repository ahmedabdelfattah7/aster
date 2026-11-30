import Foundation

/// What a line in the notes file is for.
public enum NoteCategory: Hashable, Sendable {
    case reminder
    case funny
    case motivational
    /// Any other heading — the heading text is the category name.
    case custom(String)
    /// `# React: <trigger>` — extra lines for a built-in situation.
    case reaction(String)

    public var key: String {
        switch self {
        case .reminder: "reminder"
        case .funny: "funny"
        case .motivational: "motivational"
        case .custom(let name): "custom:\(name.lowercased())"
        case .reaction(let trigger): "react:\(trigger)"
        }
    }

    public var displayName: String {
        switch self {
        case .reminder: "Reminders"
        case .funny: "Funny"
        case .motivational: "Motivational"
        case .custom(let name): name
        case .reaction(let trigger): "React: \(trigger)"
        }
    }
}

public struct NoteItem: Hashable, Sendable, Identifiable {
    /// Stable across edits as long as the text and category stay the same.
    public var id: String { category.key + "|" + text.lowercased() }
    public var text: String
    public var category: NoteCategory
    public var section: String
    /// `@every 30m` — this item repeats on its own interval (seconds).
    public var interval: TimeInterval?
    /// `@at 17:30` — fire daily at these times (minutes since midnight).
    public var dailyAt: [Int]
    /// Written as a checkbox (`- [ ]` / `- [x]`).
    public var isTask: Bool
    public var isDone: Bool
    public var line: Int

    public init(text: String, category: NoteCategory, section: String, interval: TimeInterval? = nil,
                dailyAt: [Int] = [], isTask: Bool = false, isDone: Bool = false, line: Int = 0) {
        self.text = text
        self.category = category
        self.section = section
        self.interval = interval
        self.dailyAt = dailyAt
        self.isTask = isTask
        self.isDone = isDone
        self.line = line
    }

    /// Done tasks aren't shown anymore.
    public var isActive: Bool { !isDone }
    public var isScheduled: Bool { interval != nil || !dailyAt.isEmpty }
}

public struct NotesDocument: Equatable, Sendable {
    public var items: [NoteItem]
    public var warnings: [String]

    public init(items: [NoteItem] = [], warnings: [String] = []) {
        self.items = items
        self.warnings = warnings
    }

    public static let empty = NotesDocument()

    public func items(in category: NoteCategory) -> [NoteItem] {
        items.filter { $0.category == category && $0.isActive }
    }

    /// Everything Aster may say at random (not reaction-specific lines).
    public var sayable: [NoteItem] {
        items.filter {
            guard $0.isActive else { return false }
            if case .reaction = $0.category { return false }
            return true
        }
    }

    /// Reminders that rotate on the global interval.
    public var rotatingReminders: [NoteItem] {
        items(in: .reminder).filter { !$0.isScheduled }
    }

    /// Items with their own `@every` / `@at` schedule (any category).
    public var scheduled: [NoteItem] {
        items.filter { $0.isActive && $0.isScheduled }
    }

    public func reactionLines(for trigger: String) -> [String] {
        items(in: .reaction(trigger.lowercased())).map(\.text)
    }

    public var countsByCategory: [(String, Int)] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for item in items where item.isActive {
            let name = item.category.displayName
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        return order.map { ($0, counts[$0] ?? 0) }
    }

    /// Tasks that are checked in `new` but were unchecked in `old`.
    public static func newlyCompleted(old: NotesDocument, new: NotesDocument) -> [NoteItem] {
        let wasOpen = Set(old.items.filter { $0.isTask && !$0.isDone }.map { $0.text.lowercased() })
        return new.items.filter { $0.isTask && $0.isDone && wasOpen.contains($0.text.lowercased()) }
    }
}

/// Parses the human-friendly Markdown notes format. See README → "Notes file".
public enum NotesParser {
    public static func parse(_ text: String) -> NotesDocument {
        var items: [NoteItem] = []
        var warnings: [String] = []
        var category: NoteCategory = .custom("Notes")
        var section = "Notes"
        var sectionInterval: TimeInterval?
        var inFence = false
        var inComment = false

        for (index, rawLine) in text.components(separatedBy: .newlines).enumerated() {
            let lineNumber = index + 1
            var line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if inFence { continue }
            if inComment {
                if let end = line.range(of: "-->") {
                    inComment = false
                    line = String(line[end.upperBound...]).trimmingCharacters(in: .whitespaces)
                } else {
                    continue
                }
            }
            if let start = line.range(of: "<!--") {
                if let end = line.range(of: "-->", range: start.upperBound..<line.endIndex) {
                    line.removeSubrange(start.lowerBound..<end.upperBound)
                    line = line.trimmingCharacters(in: .whitespaces)
                } else {
                    inComment = true
                    line = String(line[..<start.lowerBound]).trimmingCharacters(in: .whitespaces)
                }
            }
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#") {
                var heading = String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
                let (cleaned, interval, _, bad) = extractSchedule(from: heading)
                heading = cleaned
                sectionInterval = interval
                if !bad.isEmpty { warnings.append("Line \(lineNumber): couldn't understand \(bad.joined(separator: ", "))") }
                (category, section) = classify(heading: heading)
                continue
            }

            guard var body = listItemBody(line) else { continue }

            var isTask = false
            var isDone = false
            if body.hasPrefix("[ ]") || body.hasPrefix("[x]") || body.hasPrefix("[X]") {
                isTask = true
                isDone = !body.hasPrefix("[ ]")
                body = String(body.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            }

            let (text, interval, times, bad) = extractSchedule(from: body)
            if !bad.isEmpty { warnings.append("Line \(lineNumber): couldn't understand \(bad.joined(separator: ", "))") }
            guard !text.isEmpty else { continue }

            items.append(NoteItem(
                text: text, category: category, section: section,
                interval: interval ?? sectionInterval, dailyAt: times,
                isTask: isTask, isDone: isDone, line: lineNumber
            ))
        }
        return NotesDocument(items: items, warnings: warnings)
    }

    /// `- foo`, `* foo`, `+ foo`, `1. foo`, `1) foo` → `foo`.
    static func listItemBody(_ line: String) -> String? {
        if let first = line.first, "-*+".contains(first) {
            let rest = line.dropFirst()
            guard rest.first == " " else { return nil }
            return rest.trimmingCharacters(in: .whitespaces)
        }
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")" else { return nil }
        let after = rest.dropFirst()
        guard after.first == " " else { return nil }
        return after.trimmingCharacters(in: .whitespaces)
    }

    static func classify(heading: String) -> (NoteCategory, String) {
        var title = heading
        // Explicit override: "# Anything [funny]"
        if title.hasSuffix("]"), let open = title.lastIndex(of: "[") {
            let tag = title[title.index(after: open)..<title.index(before: title.endIndex)]
                .trimmingCharacters(in: .whitespaces).lowercased()
            let base = String(title[..<open]).trimmingCharacters(in: .whitespaces)
            switch tag {
            case "reminder", "reminders", "remind": return (.reminder, base)
            case "funny", "fun", "jokes": return (.funny, base)
            case "motivational", "motivation", "quotes": return (.motivational, base)
            case "custom": return (.custom(base.isEmpty ? "Custom" : base), base)
            default: title = base
            }
        }
        let lower = title.lowercased()
        for prefix in ["react:", "react to:", "when:", "on:"] where lower.hasPrefix(prefix) {
            let trigger = lower.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: " ", with: "-")
            return (.reaction(trigger), title)
        }
        func has(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        if has(["remind", "note", "todo", "to do", "to-do", "task"]) { return (.reminder, title) }
        if has(["fun", "joke", "sentence", "sarcas", "quip", "lol", "silly"]) { return (.funny, title) }
        if has(["motiv", "inspir", "quote", "wisdom", "affirm", "encourag"]) { return (.motivational, title) }
        return (.custom(title.isEmpty ? "Custom" : title), title)
    }

    /// Pulls `@every 30m` and `@at 17:30` out of a line.
    /// Returns the cleaned text, interval, daily times, and unparseable tokens.
    static func extractSchedule(from text: String) -> (String, TimeInterval?, [Int], [String]) {
        guard text.contains("@") else { return (text, nil, [], []) }
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var interval: TimeInterval?
        var times: [Int] = []
        var bad: [String] = []
        var i = 0
        while i < words.count {
            let word = words[i].lowercased()
            if (word == "@every" || word == "@at"), i + 1 < words.count {
                let value = words[i + 1]
                if word == "@every" {
                    if let seconds = parseDuration(value) { interval = seconds } else { bad.append("@every \(value)") }
                } else {
                    if let minutes = parseTime(value) { times.append(minutes) } else { bad.append("@at \(value)") }
                }
                words.removeSubrange(i...(i + 1))
                continue
            }
            i += 1
        }
        let cleaned = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return (cleaned, interval, times, bad)
    }

    /// "90s", "45m", "2h", "1h30m", "1.5h" → seconds. Minimum 60 s.
    public static func parseDuration(_ raw: String) -> TimeInterval? {
        let s = raw.lowercased().trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: ".")))
        var total: Double = 0
        var number = ""
        var sawUnit = false
        for ch in s {
            if ch.isNumber || ch == "." {
                number.append(ch)
            } else {
                guard let value = Double(number) else { return nil }
                switch ch {
                case "s": total += value
                case "m": total += value * 60
                case "h": total += value * 3600
                case "d": total += value * 86400
                default: return nil
                }
                number = ""
                sawUnit = true
            }
        }
        if !number.isEmpty {
            guard let value = Double(number) else { return nil }
            total += value * 60 // bare number = minutes
            sawUnit = true
        }
        guard sawUnit, total > 0 else { return nil }
        return max(60, total)
    }

    /// "17:30", "9:05", "9am", "5:30pm" → minutes since midnight.
    public static func parseTime(_ raw: String) -> Int? {
        var s = raw.lowercased().trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: ":")))
        var offset = 0
        if s.hasSuffix("am") || s.hasSuffix("pm") {
            offset = s.hasSuffix("pm") ? 12 : 0
            s = String(s.dropLast(2))
            if offset == 0 { offset = -1 } // marker for am
        }
        let parts = s.split(separator: ":")
        guard let h = Int(parts.first ?? ""), parts.count <= 2 else { return nil }
        let m = parts.count == 2 ? Int(parts[1]) : 0
        guard let minute = m, (0..<60).contains(minute) else { return nil }
        var hour = h
        if offset == 12 && hour < 12 { hour += 12 }
        if offset == -1 && hour == 12 { hour = 0 }
        guard (0..<24).contains(hour) else { return nil }
        return hour * 60 + minute
    }
}
