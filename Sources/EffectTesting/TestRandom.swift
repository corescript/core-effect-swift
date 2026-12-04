package import CoreEffectTesting
public import Effect

/// A deterministic random generator for tests: values fed to it come out first, in order, and
/// after them draws come from a generator seeded with a fixed seed.
///
/// Fed integers serve ``nextInt()``, fed doubles ``nextDouble()`` and fed Booleans
/// ``nextBool()``; each kind is drawn independently of the others. ``runEffectTest(_:)`` runs
/// every effect with a fresh generator seeded with 0.
public final class TestRandom: Random {
    package let raw: CoreEffectTesting.TestRandom

    package init(raw: CoreEffectTesting.TestRandom) {
        self.raw = raw
    }

    /// A generator seeded with `seed` and nothing fed.
    public convenience init(seed: UInt64 = 0) {
        self.init(raw: CoreEffectTesting.TestRandom(seed: seed))
    }

    /// The next fed integer, or a seeded one when none is left.
    public func nextInt() -> Int {
        raw.nextInt()
    }

    /// The next fed double, or a seeded one in `0..<1` when none is left.
    public func nextDouble() -> Double {
        raw.nextDouble()
    }

    /// The next fed Boolean, or a seeded one when none is left.
    public func nextBool() -> Bool {
        raw.nextBool()
    }

    /// Queues `values` to be returned by ``nextInt()`` before any seeded draw.
    public func feed(ints values: [Int]) {
        raw.feed(ints: values)
    }

    /// Queues `values` to be returned by ``nextDouble()`` before any seeded draw.
    public func feed(doubles values: [Double]) {
        raw.feed(doubles: values)
    }

    /// Queues `values` to be returned by ``nextBool()`` before any seeded draw.
    public func feed(booleans values: [Bool]) {
        raw.feed(booleans: values)
    }
}

extension TestRandom: CoreRandomConvertible {
    package var coreRandom: CoreRandom { raw }
}

extension TestRandom {
    /// A layer that replaces the fiber's generator with a fresh test generator seeded with
    /// `seed`, as `TestRandom(seed:)` starts.
    public static func layer(seed: UInt64 = 0) -> Layer<NoRequirements, Never, NoRequirements> {
        Layer(core: testRandomLayer(seed: seed))
    }

    /// An effect that succeeds with the test runtime's ``TestRandom``, and dies with a defect
    /// naming the problem outside a test runtime.
    public static var current: Effect<TestRandom, Never, NoRequirements> {
        Effect<CoreEffectTesting.TestRandom, Never, NoRequirements>(
            core: CoreEffectTesting.TestRandom.current
        )
        .map(TestRandom.init(raw:))
    }

    /// An effect that queues `values` for the test runtime's generator's integers.
    public static func feedInts(_ values: [Int]) -> Effect<Void, Never, NoRequirements> {
        Effect(core: CoreEffectTesting.TestRandom.feedInts(values))
    }

    /// An effect that queues `values` for the test runtime's generator's doubles.
    public static func feedDoubles(_ values: [Double]) -> Effect<Void, Never, NoRequirements> {
        Effect(core: CoreEffectTesting.TestRandom.feedDoubles(values))
    }

    /// An effect that queues `values` for the test runtime's generator's Booleans.
    public static func feedBooleans(_ values: [Bool]) -> Effect<Void, Never, NoRequirements> {
        Effect(core: CoreEffectTesting.TestRandom.feedBooleans(values))
    }
}
