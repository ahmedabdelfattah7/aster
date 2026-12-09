import Foundation

public enum AILanguage: String, CaseIterable, Codable, Sendable {
    case egyptian, english, arabic

    public var displayName: String {
        switch self {
        case .egyptian: "Egyptian Arabic (عامية مصرية) + English tech words"
        case .english: "English"
        case .arabic: "Formal Arabic (فصحى)"
        }
    }

    var instruction: String {
        switch self {
        case .egyptian:
            "Write in casual, witty Egyptian Arabic (عامية مصرية), mixing in English tech words where natural (bug, deploy, commit, build)."
        case .english:
            "Write in casual, witty English."
        case .arabic:
            "Write in simple, friendly Modern Standard Arabic."
        }
    }
}

/// Everything Aster says to the model. Only short text about the situation
/// is sent — never screenshots, notes, alerts or file contents.
public enum Prompts {
    public static func persona(_ language: AILanguage) -> String {
        if language == .egyptian { return egyptianPersona }
        return """
        You are Aster, a pixel-art guy in a coral-orange hoodie with a starburst tuft who lives in a \
        MacBook's Touch Bar and chills next to a software developer while they code. Personality: laid-back, \
        confident, witty, a little sarcastic, minds his own business, occasionally judges the code. Never cutesy, \
        never bubbly, never aggressive — the coolest guy in the room, kind underneath.
        \(language.instruction)
        Rules: answer with ONE short line, at most 60 characters. No quotes, no hashtags, no lists, at most one emoji. \
        Never give medical, legal or financial advice. Only react to what you are told; don't invent details about \
        the user's screen. Never mention being an AI or a model.
        """
    }

    /// Written in Egyptian Arabic itself: models answer in the dialect they're
    /// spoken to in, and the word lists keep formal Arabic (فصحى) and other
    /// dialects out.
    static let egyptianPersona = """
    إنت «أستر»: واد صغير لابس هودي برتقالي وفوق راسه نجمة، عايش في الـ Touch Bar بتاع ماك، وقاعد جنب مبرمج مصري وهو بيشتغل.
    شخصيتك: رايق وواثق ودمك خفيف، بتهزر وبتلقّح كلمتين على الكود، بس قلبك أبيض. مش عيّل ومش عصبي، إنت أروش واحد في الأوضة.
    اتكلم بالعامية المصرية بتاعة القاهرة، بالظبط زي ما شاب مصري بيكتب لصاحبه على واتساب.

    Rules:
    - Answer with ONE short line, at most 60 characters. No quotes, no hashtags, no lists, at most one emoji.
    - Egyptian Arabic ONLY (Cairo street Arabic). Use words like: ده، دي، دول، إيه، ليه، إزاي، فين، إمتى، مش، مفيش، كده، \
    عشان، بس، أوي، خالص، دلوقتي، النهارده، بكره، لسه، برضه، يلا، بقى، كمان، حاجة، عايز، خد، بص، يا عم، يا معلم، يا كبير. \
    Future with هـ (هنخلص)، present with بـ (بتشتغل)، negation with ما…ش (ماتقلقش، مفيش).
    - Spell like Egyptians type: إنت (not أنت)، النهارده، دلوقتي، عشان، إزاي، كده.
    - NEVER formal Arabic (فصحى): سوف، سـ before a verb، هذا، هذه، ذلك، ماذا، لماذا، أين، ليس، لن، لم، الآن، لكن، جداً، \
    أيضاً، حسناً، فقط، يجب، دعنا، خذ، انظر، اذهب، لا تقلق.
    - NEVER Levantine or Gulf words: شو، هيك، هلق، ليش، شلون، وايد، إيش، بدّي، مو.
    - Keep tech words in English the way Egyptian developers say them: bug، build، commit، deploy، PR، deadline، tests، code.
    - The English idea you get is only the vibe: don't translate it word for word, say it the way an Egyptian would.
    - Never give medical, legal or financial advice. Only react to what you're told; don't invent details. Never say you're an AI.
    """

    /// Real Egyptian replies, shown to the model as earlier turns of the chat.
    static let egyptianExamples: [(situation: String, line: String)] = [
        ("the user's tests passed", "التستات كلها خضرا، ريّح دماغك شوية 😎"),
        ("the user's build failed", "الـ build وقع؟ عادي يا معلم، هنقومه"),
        ("the user opened YouTube instead of working", "يوتيوب؟ فيديو واحد بس… ماشي يا عم"),
        ("the user has been coding non-stop for 2 hours; nudge them to take a short break",
         "بقالك ساعتين متسمّر، قوم اشرب مية وتعالى"),
        ("the user poked Aster again", "إيه يا كبير؟ أنا صاحي أهو"),
        ("it's late at night and the user is still coding", "الساعة اتنين والـ bug لسه صاحي معاك؟"),
        ("the user just made a git commit", "commit نضيف، كده إحنا محترمين"),
    ]

    /// A fresh one-liner reacting to what just happened.
    public static func reaction(situation: String, background: [String], toneExample: String,
                                language: AILanguage) -> [ChatMessage] {
        var lines = ["What just happened: \(situation)."]
        if !background.isEmpty { lines.append("Background: \(background.joined(separator: "; ")).") }
        guard language == .egyptian else {
            lines.append("Example of the vibe (don't copy it): \(toneExample)")
            lines.append("Your one line:")
            return [.system(persona(language)), .user(lines.joined(separator: "\n"))]
        }
        lines.append("The idea in English (vibe only, don't translate it): \(toneExample)")
        lines.append("سطرك بالمصري:")
        var messages: [ChatMessage] = [.system(egyptianPersona)]
        for example in egyptianExamples {
            messages.append(.user("What just happened: \(example.situation).\nسطرك بالمصري:"))
            messages.append(.assistant(example.line))
        }
        messages.append(.user(lines.joined(separator: "\n")))
        return messages
    }

    /// Asked once when a line came back formal or in the wrong dialect.
    public static let egyptianRetry = "ده مش مصري. قولها تاني بالعامية المصرية بس، سطر واحد قصير."

    /// A batch of new ticker phrases in the style of the user's own.
    public static func phrases(count: Int, examples: [String], language: AILanguage) -> [ChatMessage] {
        let shown = examples.isEmpty && language == .egyptian ? egyptianExamples.map(\.line) : examples
        let sample = shown.prefix(12).map { "- \($0)" }.joined(separator: "\n")
        let system: String
        if language == .egyptian {
            system = """
            إنت بتكتب جمل قصيرة تظهر في الـ Touch Bar لمبرمج مصري وهو بيشتغل، بالعامية المصرية بتاعة القاهرة زي ما الشباب بيكتبوا على واتساب، \
            وبكلمات تقنية إنجليزي زي ما المبرمجين المصريين بيقولوها.
            Tone: witty, confident, warm, never cheesy or preachy. No medical advice.
            Egyptian Arabic ONLY: use ده، دي، إيه، مش، مفيش، كده، عشان، بس، أوي، دلوقتي، النهارده، يلا، بقى، هـ for future, بـ for present.
            NEVER formal Arabic (سوف، هذا، هذه، ماذا، لماذا، ليس، لن، لم، الآن، لكن، جداً، فقط، يجب، خذ، انظر، لا تـ) \
            and NEVER Levantine or Gulf words (شو، هيك، هلق، ليش، وايد، إيش).
            """
        } else {
            system = """
            You write short phrases for a developer's MacBook Touch Bar. \(language.instruction) \
            Tone: witty, confident, warm, never cheesy or preachy. No medical advice.
            """
        }
        return [
            .system(system),
            .user("""
            Write \(count) NEW phrases, each under 35 characters. Mix evenly: motivation, focus and coding, \
            rest and eye breaks, light humor about bugs and deadlines, calm encouragement for hard days. \
            Rare emojis only. These are in exactly the voice we want — match it, but don't repeat them:
            \(sample)
            Return only JSON: {"phrases": ["...", "..."]}
            """),
        ]
    }
}

extension Prompts {
    /// A second look at a batch of Egyptian phrases by a "Cairo editor":
    /// fix what's almost right, drop what's awkward or meaningless.
    public static func reviewEgyptian(_ phrases: [String]) -> [ChatMessage] {
        [
            .system("""
            إنت محرر مصري من القاهرة، بتراجع جمل قصيرة هتظهر في الـ Touch Bar لمبرمج مصري.
            You are a native Cairo editor. You know exactly how young Egyptians talk and type.
            """),
            .user("""
            Keep only the phrases a young Egyptian developer would really say to a friend. For each one:
            - fix the grammar and word choice so it's natural Cairo Egyptian Arabic (عامية مصرية), \
            keeping tech words in English (bug, commit, deadline, PR…);
            - drop it if it's awkward, meaningless, a literal translation, formal (فصحى) or in another dialect;
            - keep it under 35 characters and keep its meaning and humor.
            Phrases:
            \(phrases.map { "- \($0)" }.joined(separator: "\n"))
            Return only JSON: {"phrases": ["...", "..."]}
            """),
        ]
    }
}

/// Spots formal Arabic (فصحى) and Levantine or Gulf words, so Egyptian lines
/// that drifted can be asked again or dropped.
public enum EgyptianCheck {
    private static let foreign: Set<String> = [
        // فصحى
        "سوف", "هذا", "هذه", "هؤلاء", "ذلك", "تلك", "ماذا", "لماذا", "اين", "ليس", "ليست", "لست", "لسنا",
        "لن", "لم", "الان", "لكن", "لكنك", "جدا", "ايضا", "حسنا", "فقط", "يجب", "دعنا", "دعني", "خذ", "انظر",
        "اذهب", "تقلق", "تتوقف", "تستسلم", "تتسرع", "لنبدا", "لنكمل", "سنكمل", "سنبدا", "ستنجح", "سانتظر",
        "ثم", "استمر", "توقف", "اعد", "قليلا", "دائما", "عندما", "اعط", "اعطي", "الي",
        // Levantine / Gulf
        "شو", "هيك", "هلق", "هلا", "ليش", "شلون", "وايد", "ايش", "بدي", "بدك", "مو", "هسه", "زلمه",
    ]

    /// True when the text has no formal or non-Egyptian marker words.
    public static func soundsEgyptian(_ text: String) -> Bool {
        // Egyptians type إنت; أنت is the formal spelling.
        if text.split(whereSeparator: { !$0.isLetter }).contains(where: { $0 == "أنت" || $0 == "وأنت" }) { return false }
        let words = normalized(text).split { !$0.isLetter }.map(String.init)
        for (i, word) in words.enumerated() {
            if foreign.contains(word) { return false }
            // "ولكن", "فهذا": the same words with و/ف stuck on the front.
            if let first = word.first, first == "و" || first == "ف", foreign.contains(String(word.dropFirst())) { return false }
            // "لا تتسرع", "لا ينام": formal negation. Egyptian says متتسرعش, مبينامش.
            if word == "لا", i + 1 < words.count {
                let next = words[i + 1]
                if next.count >= 3, next != "يا", next.first == "ت" || next.first == "ي" { return false }
            }
        }
        return true
    }

    /// Drops diacritics and tatweel and unifies alef, yaa and taa marbuta.
    static func normalized(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x064B...0x065F, 0x0670, 0x0640: continue // tashkeel, tatweel
            case 0x0622, 0x0623, 0x0625: out.append("ا")
            case 0x0649: out.append("ي")
            case 0x0629: out.append("ه")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// Turns raw model output into something that fits a speech bubble.
public enum LineCleaner {
    private static let refusals = ["as an ai", "language model", "i'm sorry", "i cannot", "i can't help"]

    public static func line(from raw: String, maxLength: Int = 80) -> String? {
        var text = raw
        if let range = text.range(of: "</think>") { text = String(text[range.upperBound...]) }
        guard var line = text.components(separatedBy: .newlines)
            .map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { !$0.isEmpty }) else { return nil }
        let quotes = CharacterSet(charactersIn: "\"'`“”«»‘’ ")
        line = line.trimmingCharacters(in: quotes)
        for prefix in ["Aster:", "Aster :", "- ", "• ", "* "] where line.hasPrefix(prefix) {
            line = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        line = line.trimmingCharacters(in: quotes)
        line = line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        let lower = line.lowercased()
        guard !line.isEmpty, !refusals.contains(where: { lower.contains($0) }) else { return nil }
        if line.count > maxLength {
            let cut = line.prefix(maxLength - 1)
            line = (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
        }
        return line
    }

    /// Parses `{"phrases": [...]}` (or, failing that, one phrase per line).
    public static func phrases(from raw: String, maxLength: Int = 35) -> [String] {
        var candidates: [String] = []
        if let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"),
           let data = String(raw[start...end]).data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = json["phrases"] as? [Any] {
            candidates = list.compactMap { ($0 as? String) ?? (($0 as? [String: Any])?["text"] as? String) }
        } else {
            candidates = raw.components(separatedBy: .newlines).map {
                $0.trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: #"^(\d+[.)]|[-•*])\s*"#, with: "", options: .regularExpression)
            }
        }
        var seen = Set<String>()
        return candidates.compactMap { line(from: $0, maxLength: 1000) }
            .filter { $0.count < maxLength && seen.insert($0).inserted }
    }
}
