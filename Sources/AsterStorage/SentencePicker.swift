import Foundation

/// Picks the next thing to say without repeating itself too often.
///
/// Strategy: never pick one of the most recently shown items (the window
/// scales with the pool size), and among the rest prefer things that haven't
/// been shown for a long time (or ever). Works on plain string IDs so it can
/// serve both notes and built-in lines.
public struct SentencePicker: Sendable {
    private var recent: [String] = []
    private var lastShown: [String: Date] = [:]
    private let memory: Int

    public init(memory: Int = 40) {
        self.memory = memory
    }

    /// How many of the latest picks are off-limits for a pool of `count`.
    static func window(for count: Int) -> Int {
        guard count > 1 else { return 0 }
        return min(count - 1, max(1, Int((Double(count) * 0.6).rounded(.down))), 25)
    }

    public mutating func pick<G: RandomNumberGenerator>(from ids: [String], now: Date, using rng: inout G) -> String? {
        let pool = Array(Set(ids)).sorted() // stable order for deterministic tests
        guard !pool.isEmpty else { return nil }
        let blocked = Set(recent.suffix(Self.window(for: pool.count)))
        let candidates = pool.filter { !blocked.contains($0) }
        let choices = candidates.isEmpty ? pool : candidates

        // Weight: never shown → big weight; otherwise grows with age (capped).
        let weights = choices.map { id -> Double in
            guard let last = lastShown[id] else { return 6 }
            let hours = max(0, now.timeIntervalSince(last)) / 3600
            return 1 + min(4, hours)
        }
        let total = weights.reduce(0, +)
        var roll = Double.random(in: 0..<total, using: &rng)
        var chosen = choices[choices.count - 1]
        for (id, w) in zip(choices, weights) {
            roll -= w
            if roll < 0 {
                chosen = id
                break
            }
        }
        markShown(chosen, at: now)
        return chosen
    }

    public mutating func markShown(_ id: String, at date: Date) {
        recent.append(id)
        if recent.count > memory { recent.removeFirst(recent.count - memory) }
        lastShown[id] = date
    }

    public func wasRecentlyShown(_ id: String, within count: Int) -> Bool {
        recent.suffix(count).contains(id)
    }
}
