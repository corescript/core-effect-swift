/// A source of random numbers that effects draw from, as Effect's `Random` service.
///
/// The fiber's generator is the value of ``References/random``: ``LiveRandom`` by default, a
/// seeded generator under ``Effect/withRandomSeed(_:)-(UInt64)`` or a test runtime. Every random
/// operation of the runtime, the `Effect.random…` effects and ``Schedule/jittered()``, goes
/// through it.
public protocol Random: Sendable {
    /// The next random integer; Effect's generators draw a safe integer, uniformly distributed in
    /// `-(2^53 - 1)...(2^53 - 1)`, so the values round-trip through JavaScript numbers.
    func nextInt() -> Int

    /// The next random number, uniformly distributed in `0..<1`.
    func nextDouble() -> Double

    /// The next random Boolean; by default `true` when ``nextDouble()`` exceeds `0.5`, as in
    /// Effect.
    func nextBool() -> Bool
}

extension Random {
    /// `true` when ``nextDouble()`` exceeds `0.5`.
    public func nextBool() -> Bool {
        nextDouble() > 0.5
    }
}

extension References {
    /// The generator random effects draw from; an `any` ``Random``, by default ``LiveRandom``.
    public static let random = Reference("effect/Random") { LiveRandom() as any Random }
}

/// The system's generator, `SystemRandomNumberGenerator`: cryptographically secure and
/// unseeded.
public struct LiveRandom: Random {
    /// Creates the system generator.
    public init() {}

    /// A random safe integer from the system generator, uniformly distributed in
    /// `-(2^53 - 1)...(2^53 - 1)`, as Effect's.
    public func nextInt() -> Int {
        var generator = SystemRandomNumberGenerator()
        let maxSafe = 9_007_199_254_740_991
        return Int.random(in: -maxSafe...maxSafe, using: &generator)
    }

    /// A random number in `0..<1` from the system generator.
    public func nextDouble() -> Double {
        var generator = SystemRandomNumberGenerator()
        return Double.random(in: 0..<1, using: &generator)
    }
}
