import CoreEffect

/// An asynchronous queue that fibers offer items to and take items from, with a typed end:
/// Effect 4's unified `Queue`, which absorbed `Mailbox`.
///
/// A bounded queue applies its ``Strategy`` when full. Ending it stops new offers while takers
/// drain the buffered items and the offers already waiting; once drained, every take fails with
/// the ending cause: ``Done`` after ``Enqueue/end`` (available when `Failure` is `Done<Void>`),
/// or the typed `Failure` given to ``Enqueue/fail(_:)``. ``shutdown`` instead discards
/// everything at once and interrupts every waiter.
///
/// Waiting is interruptible and fair: waiting offers are served oldest first, and when items
/// arrive the oldest waiting takers are woken. Items leave the queue in the order they entered
/// it; woken takers take them as they resume, so which of them gets which item is not fixed. An
/// interrupted wait loses no item.
public final class Queue<Element: Sendable, Failure: Error>: Enqueue, Dequeue {
    /// What a bounded queue does with an item offered while it is full.
    public enum Strategy: Sendable, Equatable {
        /// Backpressure: the offer waits until there is room.
        case suspend
        /// The incoming item is dropped and the offer succeeds with `false`.
        case dropping
        /// The oldest buffered item is dropped to make room.
        case sliding

        var raw: CoreEffect.Queue.Strategy {
            switch self {
            case .suspend: .suspend
            case .dropping: .dropping
            case .sliding: .sliding
            }
        }

        init(raw: CoreEffect.Queue.Strategy) {
            switch raw {
            case .suspend: self = .suspend
            case .dropping: self = .dropping
            case .sliding: self = .sliding
            }
        }
    }

    let raw: CoreEffect.Queue

    /// Creates an open, empty queue holding at most `capacity` items.
    ///
    /// A capacity of `0` makes a rendezvous queue, where an offer waits for a taker.
    public init(capacity: Int = .max, strategy: Strategy = .suspend) {
        raw = CoreEffect.Queue(capacity: capacity, strategy: strategy.raw)
    }

    /// An effect that creates an open, empty queue holding at most `capacity` items.
    public static func make(
        capacity: Int = .max,
        strategy: Strategy = .suspend
    ) -> Effect<Queue, Never, NoRequirements> {
        .sync { Queue(capacity: capacity, strategy: strategy) }
    }

    /// An effect that creates a queue whose offers wait while it holds `capacity` items.
    public static func bounded(capacity: Int) -> Effect<Queue, Never, NoRequirements> {
        make(capacity: capacity)
    }

    /// An effect that creates a queue without a capacity.
    public static func unbounded() -> Effect<Queue, Never, NoRequirements> {
        make()
    }

    /// An effect that creates a queue that drops the items offered while it is full.
    public static func dropping(capacity: Int) -> Effect<Queue, Never, NoRequirements> {
        make(capacity: capacity, strategy: .dropping)
    }

    /// An effect that creates a queue that drops its oldest item to make room for a new one.
    public static func sliding(capacity: Int) -> Effect<Queue, Never, NoRequirements> {
        make(capacity: capacity, strategy: .sliding)
    }

    /// The most items the queue buffers; `Int.max` when it is unbounded.
    public var capacity: Int { raw.capacity }

    /// What the queue does with an item offered while it is full.
    public var strategy: Strategy { Strategy(raw: raw.strategy) }

    /// The number of items buffered, read at once; `0` once the queue is done.
    public func countSync() -> Int {
        raw.countSync()
    }

    /// An effect that succeeds with the number of items buffered; `0` once the queue is done.
    public var count: Effect<Int, Never, NoRequirements> {
        typed(raw.count, as: Int.self)
    }

    /// An effect that succeeds with whether no item is buffered.
    public var isEmpty: Effect<Bool, Never, NoRequirements> {
        typed(raw.isEmpty, as: Bool.self)
    }

    /// An effect that succeeds with whether the queue holds `capacity` items.
    public var isFull: Effect<Bool, Never, NoRequirements> {
        typed(raw.isFull, as: Bool.self)
    }
}
