/// The consumer side of a queue: taking items from it, and waiting for it to end.
///
/// Every wait is interruptible and loses nothing: items handed to a taker that is interrupted
/// before it receives them go to the next taker or back to the front. Once the queue has ended
/// and is drained, takes fail with the ending cause: ``Done`` after ``Enqueue/end``, the typed
/// failure the queue ended with, or an interruption after ``Enqueue/shutdown``. ``Queue``
/// conforms; pass a queue as `some Dequeue<Element, Failure>` to hand out only its consumer
/// side.
public protocol Dequeue<Element, Failure>: Sendable {
    /// The items the queue holds.
    associatedtype Element: Sendable
    /// The typed failure takes fail with once the queue has ended with one.
    associatedtype Failure: Error

    /// An effect that takes the oldest item, waiting interruptibly while the queue is empty.
    var take: Effect<Element, Failure, NoRequirements> { get }

    /// An effect that takes every buffered item, at least one, waiting interruptibly for one.
    var takeAll: Effect<[Element], Failure, NoRequirements> { get }

    /// An effect that takes at most `max` items, waiting interruptibly until at least `min` of
    /// them (at most the capacity) are buffered.
    ///
    /// A queue that has ended yields what is left without waiting for `min`. A `min` or `max` of
    /// `0` or less succeeds with no items at once.
    func take(min: Int, max: Int) -> Effect<[Element], Failure, NoRequirements>

    /// An effect that takes the oldest item without waiting, or succeeds with `nil` when none is
    /// buffered or the queue is done.
    var poll: Effect<Element?, Never, NoRequirements> { get }

    /// Takes the oldest item at once, or returns `nil` when none is buffered or the queue is
    /// done.
    func pollSync() -> Element?

    /// An effect that succeeds with the oldest item without taking it, waiting interruptibly
    /// while the queue is empty; once the queue is done, it fails as ``take`` does.
    var peek: Effect<Element, Failure, NoRequirements> { get }

    /// An effect that takes every buffered item without waiting, admitting waiting offers into
    /// the room it makes.
    ///
    /// Once the queue is done, it succeeds with no items if it ended with ``Done`` and fails with
    /// the ending cause otherwise.
    @_disfavoredOverload
    var clear: Effect<[Element], Failure, NoRequirements> { get }

    /// An effect that waits, interruptibly, until the queue is done: ended and drained, or shut
    /// down.
    ///
    /// It succeeds when the queue ended with ``Done`` and fails with the ending cause otherwise.
    @_disfavoredOverload
    var awaitTermination: Effect<Void, Failure, NoRequirements> { get }

    /// An effect that succeeds with the number of items buffered; `0` once the queue is done.
    var count: Effect<Int, Never, NoRequirements> { get }

    /// The number of items buffered, read at once; `0` once the queue is done.
    func countSync() -> Int

    /// An effect that succeeds with whether no item is buffered.
    var isEmpty: Effect<Bool, Never, NoRequirements> { get }

    /// An effect that succeeds with whether the queue holds as many items as its capacity.
    var isFull: Effect<Bool, Never, NoRequirements> { get }
}

// `clear` and `awaitTermination` never fail with `Done`, so for a queue that can only end
// normally they cannot fail at all: Effect's `ExcludeDone<E>`.
extension Dequeue where Failure == Done<Void> {
    /// An effect that takes every buffered item without waiting; once the queue has ended, it
    /// succeeds with no items.
    public var clear: Effect<[Element], Never, NoRequirements> {
        let cleared: Effect<[Element], Failure, NoRequirements> = self.clear
        return Effect(raw: cleared.raw)
    }

    /// An effect that waits, interruptibly, until the queue has ended and is drained, or is shut
    /// down.
    public var awaitTermination: Effect<Void, Never, NoRequirements> {
        let terminated: Effect<Void, Failure, NoRequirements> = self.awaitTermination
        return Effect(raw: terminated.raw)
    }
}
