import CoreEffect

// Each random effect comes twice, as the constructors do: an overload that needs no annotation
// and a disfavored one for any failure and requirements, which a contextual type selects.

extension Effect where Success == any Random, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the fiber's ``Random`` generator, the value of
    /// ``References/Random``.
    public static var random: Effect { Effect(raw: currentRandom) }
}

extension Effect where Success == Double, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with a random number in `0..<1`, as Effect's `Random.next`.
    public static var randomDouble: Effect { Effect(raw: .randomDouble) }

    /// An effect that succeeds with a random number in `range`, as Effect's
    /// `Random.nextBetween`; the upper bound is excluded even when rounding would reach it.
    public static func random(in range: Range<Double>) -> Effect {
        Effect(raw: .random(in: range))
    }
}

extension Effect where Success == Int, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with a random integer from ``Random/nextInt()``, as Effect's
    /// `Random.nextInt`: a safe integer for Effect's generators.
    public static var randomInt: Effect { Effect(raw: .randomInt) }

    /// An effect that succeeds with a random integer in `range`, bounds included, as Effect's
    /// `Random.nextIntBetween`.
    public static func randomInt(in range: ClosedRange<Int>) -> Effect {
        Effect(raw: .randomInt(in: range))
    }

    /// An effect that succeeds with a random integer in `range`, the upper bound excluded, as
    /// Effect's `Random.nextIntBetween` with `halfOpen`.
    public static func randomInt(in range: Range<Int>) -> Effect {
        Effect(raw: .randomInt(in: range))
    }
}

extension Effect where Success == Bool, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with a random Boolean, as Effect's `Random.nextBoolean`.
    public static var randomBool: Effect { Effect(raw: .randomBool) }
}

extension Effect where Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with `elements` in a random order, as Effect's `Random.shuffle`:
    /// a Fisher–Yates shuffle drawing one number per position.
    public static func shuffled<Element>(_ elements: [Element]) -> Effect
    where Success == [Element] {
        Effect(raw: shuffledEffect(elements))
    }
}

extension Effect where Success == any Random {
    /// An effect that succeeds with the fiber's ``Random`` generator.
    @_disfavoredOverload
    public static var random: Effect { Effect(raw: currentRandom) }
}

extension Effect where Success == Double {
    /// An effect that succeeds with a random number in `0..<1`.
    @_disfavoredOverload
    public static var randomDouble: Effect { Effect(raw: .randomDouble) }

    /// An effect that succeeds with a random number in `range`, the upper bound excluded.
    @_disfavoredOverload
    public static func random(in range: Range<Double>) -> Effect {
        Effect(raw: .random(in: range))
    }
}

extension Effect where Success == Int {
    /// An effect that succeeds with a random integer from ``Random/nextInt()``.
    @_disfavoredOverload
    public static var randomInt: Effect { Effect(raw: .randomInt) }

    /// An effect that succeeds with a random integer in `range`, bounds included.
    @_disfavoredOverload
    public static func randomInt(in range: ClosedRange<Int>) -> Effect {
        Effect(raw: .randomInt(in: range))
    }

    /// An effect that succeeds with a random integer in `range`, the upper bound excluded.
    @_disfavoredOverload
    public static func randomInt(in range: Range<Int>) -> Effect {
        Effect(raw: .randomInt(in: range))
    }
}

extension Effect where Success == Bool {
    /// An effect that succeeds with a random Boolean.
    @_disfavoredOverload
    public static var randomBool: Effect { Effect(raw: .randomBool) }
}

extension Effect {
    /// An effect that succeeds with `elements` in a random order.
    @_disfavoredOverload
    public static func shuffled<Element>(_ elements: [Element]) -> Effect
    where Success == [Element] {
        Effect(raw: shuffledEffect(elements))
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect with a generator seeded with `seed`, restarted each time the effect runs,
    /// as Effect's `Random.withSeed`; the generator is ``SeededRandom``.
    public func withRandomSeed(_ seed: UInt64) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().withRandomSeed(seed))
    }

    /// Runs the effect with a generator seeded with the UTF-8 bytes of `seed`, restarted each
    /// time the effect runs.
    public func withRandomSeed(_ seed: String) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().withRandomSeed(seed))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect with a generator seeded with `seed`, restarted each time it runs.
    public func withRandomSeed(_ seed: UInt64) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().withRandomSeed(seed))
    }

    /// Runs the scoped effect with a generator seeded with the UTF-8 bytes of `seed`, restarted
    /// each time it runs.
    public func withRandomSeed(_ seed: String) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().withRandomSeed(seed))
    }
}

private var currentRandom: RawEffect {
    RawEffect.random.map { RandomBridge.project(try unbox($0, as: (any CoreEffect.Random).self)) }
}

private func shuffledEffect<Element>(_ elements: [Element]) -> RawEffect {
    RawEffect.shuffled(elements).map { shuffled in
        try unbox(shuffled, as: [Any].self).map { try unbox($0, as: Element.self) }
    }
}
