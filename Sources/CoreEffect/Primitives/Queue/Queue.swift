import Synchronization

/// An asynchronous queue that fibers offer items to and take items from, with a typed end:
/// Effect 4's unified `Queue`, which absorbed `Mailbox`.
///
/// A bounded queue applies its ``Strategy`` when full. Ending it (``end``, ``fail(_:)``,
/// ``failCause(_:)``) stops new offers while takers drain the buffered items and the offers
/// already waiting; once drained, every take fails with the ending cause, ``Cause/Done`` after
/// ``end``. ``shutdown`` instead discards everything at once and fails every waiter.
///
/// Waiting is interruptible and fair: waiting offers are served oldest first, and when items
/// arrive the oldest waiting takers are woken. Items leave the queue in the order they entered
/// it; woken takers take them as they resume, so which of them gets which item is not fixed. An
/// interrupted offer that still waited for room does not enqueue its item. Waking a taker sets no
/// item aside: items stay in the queue, in order, until a taker takes them, so ``poll`` and
/// ``clear`` see them all, a taker interrupted first leaves them to the next one, and a woken
/// taker that finds too few left waits again, as in Effect.
public final class Queue: Sendable {
    /// What a bounded queue does with an item offered while it is full.
    public enum Strategy: Sendable, Equatable {
        /// Backpressure: the offer waits until there is room.
        case suspend
        /// The incoming item is dropped and the offer succeeds with `false`.
        case dropping
        /// The oldest buffered item is dropped to make room.
        case sliding
    }

    /// The most items the queue buffers; `Int.max` when it is unbounded.
    public let capacity: Int
    /// What the queue does with an item offered while it is full.
    public let strategy: Strategy

    let state: Mutex<QueueState>

    /// Creates an open, empty queue holding at most `capacity` items.
    ///
    /// A capacity of `0` makes a rendezvous queue, where an offer waits for a taker.
    public init(capacity: Int = .max, strategy: Strategy = .suspend) {
        self.capacity = max(0, capacity)
        self.strategy = strategy
        state = Mutex(QueueState(capacity: self.capacity, strategy: strategy))
    }

    /// An effect that creates an open, empty queue holding at most `capacity` items.
    public static func make(capacity: Int = .max, strategy: Strategy = .suspend) -> Effect {
        .sync { Queue(capacity: capacity, strategy: strategy) }
    }

    /// An effect that creates a queue whose offers wait while it holds `capacity` items.
    public static func bounded(capacity: Int) -> Effect {
        make(capacity: capacity)
    }

    /// An effect that creates a queue without a capacity.
    public static func unbounded() -> Effect {
        make()
    }

    /// An effect that creates a queue that drops the items offered while it is full.
    public static func dropping(capacity: Int) -> Effect {
        make(capacity: capacity, strategy: .dropping)
    }

    /// An effect that creates a queue that drops its oldest item to make room for a new one.
    public static func sliding(capacity: Int) -> Effect {
        make(capacity: capacity, strategy: .sliding)
    }

    /// Runs `change` under the lock, then the resumptions it decided.
    func update<Result: Sendable>(_ change: (inout QueueState) -> Result) -> Result {
        let (result, wakeups) = state.withLock { state in
            let result = change(&state)
            return (result, state.wakeups.take())
        }
        wakeups.run { id in
            .claim {
                switch self.update({ $0.consume(id) }) {
                case .finish(let effect): effect
                case .wait(let request):
                    self.waitToTake(min: request.min, max: request.max, batch: request.batch)
                }
            }
        }
        return result
    }

    // MARK: Queries

    /// The number of items buffered, read at once; `0` once the queue is done.
    public func countSync() -> Int {
        state.withLock { $0.size }
    }

    /// An effect that succeeds with the number of items buffered; `0` once the queue is done.
    public var count: Effect {
        .sync { self.countSync() }
    }

    /// An effect that succeeds with whether no item is buffered.
    public var isEmpty: Effect {
        .sync { self.countSync() == 0 }
    }

    /// An effect that succeeds with whether the queue holds `capacity` items.
    public var isFull: Effect {
        .sync { self.countSync() == self.capacity }
    }

    /// What waiting for the end of a queue ended by `cause` ends with: success for
    /// ``Cause/Done`` alone, otherwise failure with the cause, its `Done` removed.
    static func termination(_ cause: Cause) -> Effect {
        let isDone: (Cause.Reason) -> Bool = { reason in
            if case .failure(let error) = reason { error.value is Cause.Done } else { false }
        }
        guard cause.reasons.contains(where: isDone) else { return .failCause(cause) }
        let others = cause.reasons.filter { !isDone($0) }
        guard others.contains(where: { !$0.isInterruption }) else { return .void }
        return .failCause(Cause(reasons: others, annotations: cause.annotations))
    }
}
