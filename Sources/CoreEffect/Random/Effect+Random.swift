extension Effect {
    /// An effect that succeeds with the fiber's ``Random`` generator.
    public static var random: Effect {
        Effect(.withLoop { loop in .succeed(loop.random) })
    }

    /// An effect that succeeds with a random `Double` in `0..<1`, as Effect's `Random.next`.
    public static var randomDouble: Effect {
        withRandom { $0.nextDouble() }
    }

    /// An effect that succeeds with a random `Int` from ``Random/nextInt()``, as Effect's
    /// `Random.nextInt`: a safe integer for Effect's generators.
    public static var randomInt: Effect {
        withRandom { $0.nextInt() }
    }

    /// An effect that succeeds with a random `Bool`, as Effect's `Random.nextBoolean`.
    public static var randomBool: Effect {
        withRandom { $0.nextBool() }
    }

    /// An effect that succeeds with a random `Double` in `range`, as Effect's
    /// `Random.nextBetween`.
    ///
    /// The upper bound is excluded even when rounding the draw would reach it.
    public static func random(in range: Range<Double>) -> Effect {
        withRandom { random in
            let (lower, upper) = (range.lowerBound, range.upperBound)
            let value = random.nextDouble() * (upper - lower) + lower
            guard value == upper, lower < upper, upper.isFinite else { return value }
            return upper.nextDown
        }
    }

    /// An effect that succeeds with a random `Int` in `range`, bounds included, as Effect's
    /// `Random.nextIntBetween`.
    public static func randomInt(in range: ClosedRange<Int>) -> Effect {
        randomInt(from: range.lowerBound, count: Double(range.upperBound - range.lowerBound) + 1)
    }

    /// An effect that succeeds with a random `Int` in `range`, the upper bound excluded, as
    /// Effect's `Random.nextIntBetween` with `halfOpen`.
    public static func randomInt(in range: Range<Int>) -> Effect {
        randomInt(from: range.lowerBound, count: Double(range.upperBound - range.lowerBound))
    }

    private static func randomInt(from lower: Int, count: Double) -> Effect {
        withRandom { random in
            let offset = (random.nextDouble() * count).rounded(.down)
            return lower + Int(offset)
        }
    }

    /// An effect that succeeds with `elements` in a random order, as Effect's `Random.shuffle`:
    /// a Fisher–Yates shuffle drawing one `Double` per position.
    public static func shuffled(_ elements: [Any]) -> Effect {
        let elements = elements.map(Box.init)
        return withRandom { random in
            var buffer = elements
            var index = buffer.count - 1
            while index >= 1 {
                let draw = Int((random.nextDouble() * Double(index + 1)).rounded(.down))
                buffer.swapAt(index, min(index, draw))
                index -= 1
            }
            return buffer.map(\.value)
        }
    }

    /// Runs this effect with a generator seeded with `seed`, restarted each time the effect
    /// runs, as Effect's `Random.withSeed`.
    ///
    /// The generator is ISAAC, as upstream's, so a seed draws the same numbers here as in Effect.
    public func withRandomSeed(_ seed: UInt64) -> Effect {
        let effect = self
        return .suspend {
            effect.locally(References.random, SeededRandom(seed: seed) as any Random)
        }
    }

    /// Runs this effect with a generator seeded with the UTF-8 bytes of `seed`, as
    /// ``withRandomSeed(_:)-(UInt64)`` does.
    public func withRandomSeed(_ seed: String) -> Effect {
        let effect = self
        return .suspend {
            effect.locally(References.random, SeededRandom(seed: seed) as any Random)
        }
    }

    private static func withRandom(_ draw: @escaping @Sendable (any Random) -> Any) -> Effect {
        Effect(.withLoop { loop in .succeed(draw(loop.random)) })
    }
}

extension FiberLoop {
    /// The fiber's random generator.
    var random: any Random {
        context[References.random] as? any Random ?? LiveRandom()
    }
}
