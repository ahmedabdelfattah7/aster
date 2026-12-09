// The vocabulary shared by the behavior brain and the animation layer.
// Nothing in here knows about AppKit, timers or files.

/// The faces Aster can make. Each maps to a distinct pixel-art face.
public enum Face: String, CaseIterable, Codable, Sendable, Identifiable {
    case neutral, happy, sleeping, confused, surprised, thinking, laughing, annoyed
    case celebrating, working, bored, nervous, serious, disappointed, dizzy, love, sleepy

    public var id: String { rawValue }

    public var displayName: String {
        self == .love ? "Stoked" : rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    public var emoji: String {
        switch self {
        case .neutral: "🙂"
        case .happy: "😊"
        case .sleeping: "😴"
        case .confused: "😕"
        case .surprised: "😮"
        case .thinking: "🤔"
        case .laughing: "😂"
        case .annoyed: "😤"
        case .celebrating: "🥳"
        case .working: "💻"
        case .bored: "😑"
        case .nervous: "😬"
        case .serious: "😐"
        case .disappointed: "😞"
        case .dizzy: "😵"
        case .love: "🤩"
        case .sleepy: "😪"
        }
    }
}

/// Where an accessory is worn. One accessory per slot.
public enum AccessorySlot: String, CaseIterable, Codable, Sendable {
    case eyes, head, hands
}

public enum Accessory: String, CaseIterable, Codable, Sendable {
    case glasses, shades, headphones, partyHat, nightcap, coffee, laptop

    public var slot: AccessorySlot {
        switch self {
        case .glasses, .shades: .eyes
        case .headphones, .partyHat, .nightcap: .head
        case .coffee, .laptop: .hands
        }
    }

    public var displayName: String {
        switch self {
        case .glasses: "Glasses"
        case .shades: "Sunglasses"
        case .headphones: "Headphones"
        case .partyHat: "Party hat"
        case .nightcap: "Nightcap"
        case .coffee: "Coffee"
        case .laptop: "Tiny laptop"
        }
    }
}

/// What Aster is currently wearing / holding.
public struct Outfit: Equatable, Codable, Sendable {
    public var eyes: Accessory?
    public var head: Accessory?
    public var hands: Accessory?

    public init(eyes: Accessory? = nil, head: Accessory? = nil, hands: Accessory? = nil) {
        self.eyes = eyes
        self.head = head
        self.hands = hands
    }

    public subscript(slot: AccessorySlot) -> Accessory? {
        get {
            switch slot {
            case .eyes: eyes
            case .head: head
            case .hands: hands
            }
        }
        set {
            switch slot {
            case .eyes: eyes = newValue
            case .head: head = newValue
            case .hands: hands = newValue
            }
        }
    }

    public mutating func wear(_ accessory: Accessory) {
        self[accessory.slot] = accessory
    }

    public var isEmpty: Bool { eyes == nil && head == nil && hands == nil }
}

/// Little things Aster can do with its body.
public enum CharacterAction: String, CaseIterable, Codable, Sendable {
    case lookAround, hop, wander, stretch, yawn, dance, spin, sneeze, peekaboo
    case chaseBug, wave, facepalm, faint, shiver, nod, headShake, celebrate, twinkle, levitate
    case phone, sideEye

    public var displayName: String {
        switch self {
        case .lookAround: "Look around"
        case .hop: "Hop"
        case .wander: "Wander"
        case .stretch: "Stretch"
        case .yawn: "Yawn"
        case .dance: "Dance"
        case .spin: "Spin"
        case .sneeze: "Sneeze"
        case .peekaboo: "Peekaboo"
        case .chaseBug: "Chase a bug"
        case .wave: "Wave"
        case .facepalm: "Facepalm"
        case .faint: "Faint"
        case .shiver: "Shiver"
        case .nod: "Nod"
        case .headShake: "Shake head"
        case .celebrate: "Celebrate"
        case .twinkle: "Twinkle"
        case .levitate: "Levitate"
        case .phone: "Check phone"
        case .sideEye: "Side-eye"
        }
    }

    public var emoji: String {
        switch self {
        case .lookAround: "👀"
        case .hop: "🐇"
        case .wander: "🚶"
        case .stretch: "🙆"
        case .yawn: "🥱"
        case .dance: "💃"
        case .spin: "🌀"
        case .sneeze: "🤧"
        case .peekaboo: "🙈"
        case .chaseBug: "🐛"
        case .wave: "👋"
        case .facepalm: "🤦"
        case .faint: "😵"
        case .shiver: "🥶"
        case .nod: "🙂"
        case .headShake: "🙅"
        case .celebrate: "🎉"
        case .twinkle: "✨"
        case .levitate: "🛸"
        case .phone: "📱"
        case .sideEye: "🙄"
        }
    }

    /// Big, attention-grabbing actions. Suppressed in quiet modes.
    public var isBig: Bool {
        switch self {
        case .dance, .spin, .peekaboo, .chaseBug, .faint, .celebrate, .wander, .sneeze, .levitate: true
        default: false
        }
    }

    /// Tricks offered to the user in menus.
    public static let tricks: [CharacterAction] = [
        .celebrate, .dance, .sideEye, .phone, .levitate, .stretch, .peekaboo, .chaseBug, .sneeze, .twinkle,
    ]
}

public enum SpeechStyle: String, Codable, Sendable {
    /// Unprompted small talk.
    case chatter
    /// A reaction to something the user did.
    case reaction
    /// A reminder from the notes file or a timer.
    case reminder
    /// A direct reply to the user poking / asking.
    case reply
}

public struct Speech: Equatable, Sendable {
    public var text: String
    public var style: SpeechStyle
    /// How long the bubble stays up, in seconds.
    public var duration: Double
    /// Plain-English description of the situation ("the user's tests
    /// passed"). Lets the optional AI write a fresh line; nil = say as is.
    public var context: String?
    /// An example of the vibe for the AI, in Aster's own built-in words.
    /// Set when `text` is the user's own line, which never leaves the Mac;
    /// nil = `text` itself is safe to show the AI.
    public var toneExample: String?

    public init(_ text: String, style: SpeechStyle = .reaction, duration: Double? = nil, context: String? = nil,
                toneExample: String? = nil) {
        self.text = text
        self.style = style
        self.duration = duration ?? Speech.readingTime(for: text)
        self.context = context
        self.toneExample = toneExample
    }

    /// Same speech with different words (reading time recalculated).
    public func rewritten(_ newText: String) -> Speech {
        Speech(newText, style: style, duration: nil, context: nil)
    }

    /// Long enough to read comfortably, short enough to not linger.
    public static func readingTime(for text: String) -> Double {
        min(11, max(3.5, 2.4 + Double(text.count) * 0.065))
    }
}

public enum ParticleKind: String, CaseIterable, Sendable {
    case confetti, hearts, sparkles, zzz, notes, question, exclamation, sweat, anger, dust, steam
}

/// A command from the brain to the body.
public enum Directive: Equatable, Sendable {
    /// The resting expression Aster returns to.
    case mood(Face)
    /// A temporary expression, then back to the mood.
    case flash(Face, seconds: Double)
    case say(Speech)
    case stopSpeaking
    case perform(CharacterAction)
    case wear(Accessory)
    case remove(AccessorySlot)
    case undress
    case sleep
    case wake
    case burst(ParticleKind)
    /// Walk to a fraction (0...1) of the stage width.
    case walk(to: Double)
    /// Bob along to music (on/off).
    case groove(Bool)
}
