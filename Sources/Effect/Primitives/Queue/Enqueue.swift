/// The producer side of a queue: offering items to it, and ending it.
///
/// Ending the queue, with ``end``, ``fail(_:)`` or ``failCause(_:)``, stops new offers while
/// takers drain the items already offered; once drained, every take fails with the ending
/// cause. ``shutdown`` instead discards everything at once. ``Queue`` conforms; pass a queue as
/// `some Enqueue<Element, Failure>` to hand out only its producer side.
public protocol Enqueue<Element, Failure>: Sendable {
    /// The items the queue holds.
    associatedtype Element: Sendable
    /// The typed failure takers fail with once the queue has ended with one.
    associatedtype Failure: Error

    /// An effect that offers `element` and succeeds with whether the queue accepted it.
    ///
    /// A full suspending queue makes the offer wait, interruptibly, for room; an interrupted
    /// offer does not enqueue its item. A dropping queue rejects it while full, a sliding queue
    /// drops its oldest item to make room, and a queue that has ended rejects it.
    func offer(_ element: Element) -> Effect<Bool, Never, NoRequirements>

    /// Offers `element` at once and returns whether the queue accepted it; a full suspending
    /// queue and a queue that has ended reject it.
    func offerSync(_ element: Element) -> Bool

    /// An effect that offers `elements` in order and succeeds with those the queue did not
    /// accept.
    ///
    /// A suspending queue buffers what fits and waits, interruptibly, until it has taken the
    /// rest, which interruption withdraws.
    func offerAll(_ elements: some Sequence<Element>) -> Effect<[Element], Never, NoRequirements>

    /// Offers `elements` in order at once and returns those the queue did not accept.
    func offerAllSync(_ elements: some Sequence<Element>) -> [Element]

    /// An effect that ends the queue with `cause` and succeeds with whether it was open.
    ///
    /// Takers drain what is buffered and what waiting offers hold; then every take fails with
    /// `cause`. A ``Done`` failure in `cause` ends the queue normally.
    func failCause(_ cause: Cause<Failure>) -> Effect<Bool, Never, NoRequirements>

    /// Ends the queue with `cause` at once, as ``failCause(_:)`` does; returns whether it was
    /// open.
    func failCauseSync(_ cause: Cause<Failure>) -> Bool

    /// An effect that ends the queue with an interruption by the current fiber, letting takers
    /// drain it first, and succeeds with whether it was open.
    var interrupt: Effect<Bool, Never, NoRequirements> { get }

    /// An effect that shuts the queue down and succeeds with whether it was not already done.
    ///
    /// Buffered items are discarded, waiting offers succeed as rejected, and every waiting and
    /// later take fails with the ending cause if the queue was ending, otherwise with an
    /// interruption.
    var shutdown: Effect<Bool, Never, NoRequirements> { get }

    /// Shuts the queue down at once, as ``shutdown`` does; returns whether it was not already
    /// done.
    func shutdownSync() -> Bool
}

extension Enqueue {
    /// An effect that ends the queue with the typed failure `error`, as ``failCause(_:)`` does,
    /// and succeeds with whether it was open.
    public func fail(_ error: Failure) -> Effect<Bool, Never, NoRequirements> {
        failCause(.failure(error))
    }
}

// Ending normally makes takers fail with `Done`, so only a queue whose failure is `Done` can end:
// the Swift reading of Effect's `Enqueue<A, E | Done>`, as Swift has no union types.
extension Enqueue where Failure == Done<Void> {
    /// An effect that ends the queue normally and succeeds with whether it was open.
    ///
    /// Takers drain what is buffered and what waiting offers hold; then every take fails with
    /// ``Done/empty``.
    public var end: Effect<Bool, Never, NoRequirements> {
        failCause(.failure(.empty))
    }

    /// Ends the queue normally at once, as ``end`` does; returns whether it was open.
    public func endSync() -> Bool {
        failCauseSync(.failure(.empty))
    }
}
