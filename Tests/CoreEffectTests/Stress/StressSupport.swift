import CoreEffect
import Synchronization
import Testing

/// A deterministic pseudo-random sequence, so every run of a stress test mixes its operations
/// the same way; only the threads' interleaving varies.
struct Shuffle {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    /// The next number in `0..<bound`.
    mutating func below(_ bound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(state >> 33) % bound
    }
}

/// The integers effects record, in the order they record them.
final class Recorded: Sendable {
    private let storage = Mutex<[Int]>([])

    /// An effect that records `value`, an `Int`.
    func record(_ value: Any) -> Effect {
        let value = Box(value)
        return .sync { try self.append(value.unbox(as: Int.self)) }
    }

    func append(_ value: Int) {
        storage.withLock { $0.append(value) }
    }

    var values: [Int] {
        storage.withLock { $0 }
    }
}

/// A count that effects and tasks change atomically, with the highest value it reached.
final class Gauge: Sendable {
    private let state = Mutex((value: 0, peak: 0))

    /// Adds `amount`, which may be negative, and returns the new value.
    @discardableResult
    func add(_ amount: Int = 1) -> Int {
        state.withLock { state in
            state.value += amount
            state.peak = max(state.peak, state.value)
            return state.value
        }
    }

    /// An effect that adds `amount`.
    func adding(_ amount: Int = 1) -> Effect {
        .sync { self.add(amount) }
    }

    var value: Int { state.withLock { $0.value } }
    var peak: Int { state.withLock { $0.peak } }
}

/// The items as a set, after checking that none appears twice.
func distinct(_ items: [Int], sourceLocation: Testing.SourceLocation = #_sourceLocation) -> Set<Int>
{
    let set = Set(items)
    #expect(set.count == items.count, "an item was delivered twice", sourceLocation: sourceLocation)
    return set
}

/// Waits for every fiber to end and returns their exits in order.
func exits(of fibers: [Fiber]) async -> [Exit] {
    await fibers.asyncMap { await $0.awaitExit() }
}

/// An effect that runs `step`, an effect that succeeds with a `Bool`, until it succeeds with
/// `false`.
func loop(_ step: Effect) -> Effect {
    step.flatMap(as: Bool.self) { more in more ? loop(step) : .void }
}
