package import CoreEffect

/// A source of random numbers that effects draw from, as Effect's `Random` service.
///
/// The fiber's generator is the value of ``References/Random``: ``LiveRandom`` by default, a
/// seeded generator under ``Effectful/withRandomSeed(_:)-(UInt64)`` or a test runtime. Every
/// random effect, and ``Schedule/jittered()``, draws from it.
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

/// The system's generator, `SystemRandomNumberGenerator`: cryptographically secure and
/// unseeded; the default value of ``References/Random``.
public struct LiveRandom: Random {
    /// Creates the system generator.
    public init() {}

    /// A random safe integer from the system generator.
    public func nextInt() -> Int {
        CoreEffect.LiveRandom().nextInt()
    }

    /// A random number in `0..<1` from the system generator.
    public func nextDouble() -> Double {
        CoreEffect.LiveRandom().nextDouble()
    }
}

/// A generator seeded with a fixed seed, as Effect's seeded `Random`: the ISAAC generator
/// upstream uses, so a seed draws the same numbers here as in Effect.
public final class SeededRandom: Random {
    private let raw: CoreEffect.SeededRandom

    /// A generator seeded with the low 32 bits of `seed`, as Effect reads a numeric seed.
    public init(seed: UInt64) {
        raw = CoreEffect.SeededRandom(seed: seed)
    }

    /// A generator seeded with the UTF-8 bytes of `seed`.
    public init(seed: String) {
        raw = CoreEffect.SeededRandom(seed: seed)
    }

    /// The next safe integer of the sequence.
    public func nextInt() -> Int {
        raw.nextInt()
    }

    /// The next number in `0..<1` of the sequence.
    public func nextDouble() -> Double {
        raw.nextDouble()
    }

    /// The next Boolean of the sequence.
    public func nextBool() -> Bool {
        raw.nextBool()
    }
}

/// A typed generator that runs as an erased generator of its own, such as a test generator
/// wrapping the erased one; the runtime then sees that erased generator itself.
package protocol CoreRandomConvertible: Random {
    /// The erased generator this generator is.
    var coreRandom: CoreRandom { get }
}

/// An erased generator, named for the package's modules that do not import `CoreEffect`.
package typealias CoreRandom = any CoreEffect.Random

extension LiveRandom: CoreRandomConvertible {
    package var coreRandom: CoreRandom { CoreEffect.LiveRandom() }
}

extension SeededRandom: CoreRandomConvertible {
    package var coreRandom: CoreRandom { raw }
}

/// Converts generators between the typed and the erased protocol, so that a generator converted
/// one way and back is the generator it started as.
enum RandomBridge {
    static func erase(_ random: any Random) -> any CoreEffect.Random {
        (random as? any CoreRandomConvertible)?.coreRandom ?? ErasedRandom(random: random)
    }

    static func project(_ random: any CoreEffect.Random) -> any Random {
        if let erased = random as? ErasedRandom { return erased.random }
        if random is CoreEffect.LiveRandom { return LiveRandom() }
        return CoreRandomView(coreRandom: random)
    }
}

/// An erased generator as a typed one.
private struct CoreRandomView: CoreRandomConvertible {
    let coreRandom: CoreRandom

    func nextInt() -> Int { coreRandom.nextInt() }
    func nextDouble() -> Double { coreRandom.nextDouble() }
    func nextBool() -> Bool { coreRandom.nextBool() }
}

/// A typed generator as an erased one.
private struct ErasedRandom: CoreEffect.Random {
    let random: any Random

    func nextInt() -> Int { random.nextInt() }
    func nextDouble() -> Double { random.nextDouble() }
    func nextBool() -> Bool { random.nextBool() }
}
