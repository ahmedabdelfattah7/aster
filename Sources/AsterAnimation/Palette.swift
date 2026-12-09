/// Named colors ("inks") used by the pixel renderer. Keeping colors symbolic
/// lets the renderer stay platform-free and testable; the app maps inks to
/// CGColors once.
public enum Ink: UInt8, CaseIterable, Sendable {
    // Hoodie (`body` = the hood & hoodie), face, outline
    case body, bodyShade, bodyLight, outline
    case face, eye, eyeDim, shine, hype, brow, mouth, tongue, blush
    case star, starCore, starDim
    case frame, rim, lens, glint
    case phones, phonesAccent
    case cup, coffee
    case hatA, hatB, hatPom, cap, capPom
    case laptop, laptopDark, screenGlow
    case neon, pants, sneaker, sole, phoneScreen
    case sweat, zzz, heart, anger, note, sparkle, question
    case confettiA, confettiB, confettiC, confettiD
    case dust, steam, bug, shadow
}

public struct RGBA: Equatable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double

    public init(hex: UInt32, alpha: Double = 1) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
        a = alpha
    }
}

/// The first version's colors: Claude's coral everywhere (hood, face, hands),
/// warm shading, dark brown eyes with a bright shine, a peach starburst with
/// a cream core, and cream sneakers.
public enum Palette {
    /// Claude's coral orange — Aster's signature color.
    public static let coral = RGBA(hex: 0xD97757)
    public static let orange = coral

    public static func color(_ ink: Ink, dark: Bool) -> RGBA {
        switch ink {
        case .body, .face: coral
        case .bodyShade: RGBA(hex: 0xB65C3E)
        case .bodyLight: RGBA(hex: 0xEDA586)
        case .outline: dark ? RGBA(hex: 0x1A0E0A, alpha: 0.9) : RGBA(hex: 0x3E1D12, alpha: 0.9)
        case .eye, .mouth: RGBA(hex: 0x2A1712)
        case .shine: RGBA(hex: 0xFFF6EC)
        case .eyeDim: RGBA(hex: 0x9C5D47)
        case .hype: RGBA(hex: 0xFF5D8F)
        case .brow: RGBA(hex: 0x5A2E1F)
        case .tongue: RGBA(hex: 0xF27D8C)
        case .blush: RGBA(hex: 0xF49A90)
        case .star: RGBA(hex: 0xF3A07B)
        case .starCore: RGBA(hex: 0xFFE7D6)
        case .starDim: RGBA(hex: 0x9C5D47)
        case .frame: RGBA(hex: 0x1E1410)
        case .rim: RGBA(hex: 0xFFF1E4)
        case .lens: RGBA(hex: 0x16161D)
        case .glint: RGBA(hex: 0xFFFFFF)
        case .phones: RGBA(hex: 0x3A3F4B)
        case .phonesAccent: RGBA(hex: 0x8FD3FF)
        case .cup: RGBA(hex: 0xF5EFE6)
        case .coffee: RGBA(hex: 0x6B3E26)
        case .hatA: RGBA(hex: 0x6EC6FF)
        case .hatB: RGBA(hex: 0xFFD166)
        case .hatPom: RGBA(hex: 0xFF5D8F)
        case .cap: RGBA(hex: 0x5B74FF)
        case .capPom: RGBA(hex: 0xFFFFFF)
        case .laptop: RGBA(hex: 0xAEB6C1)
        case .laptopDark: RGBA(hex: 0x6E7681)
        case .screenGlow: RGBA(hex: 0xE4F3FF)
        case .neon: RGBA(hex: 0x8FD3FF)
        case .pants: RGBA(hex: 0xB65C3E)
        case .sneaker: RGBA(hex: 0xFFF1E4)
        case .sole: RGBA(hex: 0xB65C3E)
        case .phoneScreen: RGBA(hex: 0xE4F3FF)
        case .sweat: RGBA(hex: 0x7CC8FF)
        case .zzz: RGBA(hex: 0xC9D4FF)
        case .heart: RGBA(hex: 0xFF5D8F)
        case .anger: RGBA(hex: 0xFF4D4D)
        case .note: RGBA(hex: 0xFFD166)
        case .sparkle: RGBA(hex: 0xFFF3B0)
        case .question: RGBA(hex: 0xFFE08A)
        case .confettiA: RGBA(hex: 0xFF5D8F)
        case .confettiB: RGBA(hex: 0x6EC6FF)
        case .confettiC: RGBA(hex: 0xFFD166)
        case .confettiD: RGBA(hex: 0x7CE38B)
        case .dust: RGBA(hex: 0xB9B2A8, alpha: 0.8)
        case .steam: RGBA(hex: 0xE8E8E8, alpha: 0.6)
        case .bug: RGBA(hex: 0x58C46A)
        case .shadow: RGBA(hex: 0x000000, alpha: dark ? 0.35 : 0.18)
        }
    }
}

/// Particle shapes. The rows give each glyph's footprint in art units (`#` =
/// filled); the renderer draws a smooth version inside that box.
public enum Glyph: String, CaseIterable, Sendable {
    case dot, dash, zSmall, zBig, heartSmall, heartBig, note, question, exclamation
    case sparklePlus, sparkleCross, drop, bugA, bugB, speechHint, angerMark

    public var rows: [String] {
        switch self {
        case .dot: ["#"]
        case .dash: ["##"]
        case .zSmall: ["###", ".#.", "###"]
        case .zBig: ["####", "..#.", ".#..", "####"]
        case .heartSmall: [".#.", "###", ".#."]
        case .heartBig: [".#.#.", "#####", ".###.", "..#.."]
        case .note: ["..##", "..#.", "###.", "##.."]
        case .question: [".##.", "...#", "..#.", "....", "..#."]
        case .exclamation: ["#", "#", "#", ".", "#"]
        case .sparklePlus: [".#.", "###", ".#."]
        case .sparkleCross: ["#.#", ".#.", "#.#"]
        case .drop: [".#.", "###", ".#."]
        case .bugA: [".##.", "####", "#..#"]
        case .bugB: [".##.", "####", ".##."]
        case .speechHint: ["#####", "#.#.#", "#####", ".#..."]
        case .angerMark: ["#.#", ".#.", "#.#"]
        }
    }

    public var width: Int { rows.first?.count ?? 0 }
    public var height: Int { rows.count }

    /// Filled cells as (dx, dy) offsets.
    public var cells: [(Int, Int)] {
        var out: [(Int, Int)] = []
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch == "#" {
                out.append((x, y))
            }
        }
        return out
    }
}
