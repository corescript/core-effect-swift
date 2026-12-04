public import CoreEffect
import Synchronization

/// A deterministic random generator for tests: values fed to it come out first, in order, and
/// after them draws come from a generator seeded with a fixed seed.
///
/// Fed integers serve ``nextInt()``, fed doubles ``nextDouble()`` and fed Booleans
/// ``nextBool()``; each kind is drawn independently of the others.
public final class TestRandom: Random {
    private let seeded: SeededRandom
    private let fed = Mutex(Fed())

    private struct Fed {
        var ints: [Int] = []
        var doubles: [Double] = []
        var booleans: [Bool] = []
    }

    /// A generator seeded with `seed` and nothing fed.
    public init(seed: UInt64 = 0) {
        seeded = SeededRandom(seed: seed)
    }

    /// The next fed integer, or a seeded one when none is left.
    public func nextInt() -> Int {
        fed.withLock { $0.ints.isEmpty ? nil : $0.ints.removeFirst() } ?? seeded.nextInt()
    }

    /// The next fed double, or a seeded one in `0..<1` when none is left.
    public func nextDouble() -> Double {
        fed.withLock { $0.doubles.isEmpty ? nil : $0.doubles.removeFirst() } ?? seeded.nextDouble()
    }

    /// The next fed Boolean, or a seeded one when none is left.
    public func nextBool() -> Bool {
        fed.withLock { $0.booleans.isEmpty ? nil : $0.booleans.removeFirst() } ?? seeded.nextBool()
    }

    /// Queues `values` to be returned by ``nextInt()`` before any seeded draw.
    public func feed(ints values: [Int]) {
        fed.withLock { $0.ints.append(contentsOf: values) }
    }

    /// Queues `values` to be returned by ``nextDouble()`` before any seeded draw.
    public func feed(doubles values: [Double]) {
        fed.withLock { $0.doubles.append(contentsOf: values) }
    }

    /// Queues `values` to be returned by ``nextBool()`` before any seeded draw.
    public func feed(booleans values: [Bool]) {
        fed.withLock { $0.booleans.append(contentsOf: values) }
    }
}

extension TestRandom {
    /// An effect that succeeds with the test runtime's ``TestRandom``, and dies with a
    /// ``TestRuntimeDefect`` outside a test runtime.
    public static var current: Effect {
        Effect.random.flatMap { random in
            guard let random = random as? TestRandom else {
                return .die(TestRuntimeDefect.notATestRandom)
            }
            return .succeed(random)
        }
    }

    /// An effect that feeds `values` to the test runtime's generator's integers.
    public static func feedInts(_ values: [Int]) -> Effect {
        current.map { ($0 as! TestRandom).feed(ints: values) }
    }

    /// An effect that feeds `values` to the test runtime's generator's doubles.
    public static func feedDoubles(_ values: [Double]) -> Effect {
        current.map { ($0 as! TestRandom).feed(doubles: values) }
    }

    /// An effect that feeds `values` to the test runtime's generator's Booleans.
    public static func feedBooleans(_ values: [Bool]) -> Effect {
        current.map { ($0 as! TestRandom).feed(booleans: values) }
    }
}
