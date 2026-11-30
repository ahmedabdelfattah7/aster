import Foundation

/// Small, fast, deterministic RNG (SplitMix64). Deterministic seeds make the
/// behavior engine and animator reproducible in tests.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    /// Seeded from the clock — for production use.
    public static func fromClock() -> SeededRandom {
        SeededRandom(seed: UInt64(UInt(bitPattern: Int(Date().timeIntervalSince1970 * 1000))) ^ 0xA57E_12C0_FFEE)
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    public mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    public mutating func chance(_ probability: Double) -> Bool {
        unit() < probability
    }

    /// Exponentially distributed delay with the given mean — gives natural,
    /// non-metronomic spacing between spontaneous behaviors.
    public mutating func exponential(mean: Double) -> Double {
        -log(max(1e-9, 1 - unit())) * mean
    }

    public mutating func pick<T>(_ items: [T]) -> T? {
        guard !items.isEmpty else { return nil }
        return items[Int(next() % UInt64(items.count))]
    }

    /// Weighted choice. Zero/negative weights are never picked.
    public mutating func weighted<T>(_ items: [(T, Double)]) -> T? {
        let total = items.reduce(0) { $0 + max(0, $1.1) }
        guard total > 0 else { return nil }
        var roll = unit() * total
        for (item, weight) in items where weight > 0 {
            roll -= weight
            if roll < 0 { return item }
        }
        return items.last(where: { $0.1 > 0 })?.0
    }
}
