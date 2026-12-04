import CoreEffect

extension Queue {
    /// An effect that takes the oldest item, waiting interruptibly while the queue is empty.
    ///
    /// Once the queue has ended and is drained, it fails with the ending cause.
    public var take: Effect<Element, Failure, NoRequirements> {
        Effect(raw: raw.take.map { try unbox($0, as: Element.self) })
    }

    /// An effect that takes every buffered item, at least one, waiting interruptibly for one.
    public var takeAll: Effect<[Element], Failure, NoRequirements> {
        Effect(raw: raw.takeAll.map(typedArray(Element.self)))
    }

    /// An effect that takes at most `max` items, waiting interruptibly until at least `min` of
    /// them (at most the capacity) are buffered.
    ///
    /// A queue that has ended yields what is left without waiting for `min`. A `max` below `min`
    /// still waits for `min` items, then takes `max` of them, as Effect's `takeBetween` does.
    public func take(min: Int, max: Int) -> Effect<[Element], Failure, NoRequirements> {
        Effect(raw: raw.take(min: min, max: max).map(typedArray(Element.self)))
    }

    /// An effect that takes the oldest item without waiting, or succeeds with `nil` when none is
    /// buffered or the queue is done.
    public var poll: Effect<Element?, Never, NoRequirements> {
        Effect(raw: raw.poll.map(typedOptional(Element.self)))
    }

    /// Takes the oldest item at once, or returns `nil` when none is buffered or the queue is
    /// done.
    public func pollSync() -> Element? {
        raw.pollSync().map { storedElement($0, as: Element.self) }
    }

    /// An effect that succeeds with the oldest item without taking it, waiting interruptibly
    /// while the queue is empty.
    public var peek: Effect<Element, Failure, NoRequirements> {
        Effect(raw: raw.peek.map { try unbox($0, as: Element.self) })
    }

    /// An effect that takes every buffered item without waiting, admitting waiting offers into
    /// the room it makes.
    @_disfavoredOverload
    public var clear: Effect<[Element], Failure, NoRequirements> {
        Effect(raw: raw.clear.map(typedArray(Element.self)))
    }

    /// An effect that waits, interruptibly, until the queue is done; it succeeds when the queue
    /// ended with ``Done`` and fails with the ending cause otherwise.
    @_disfavoredOverload
    public var awaitTermination: Effect<Void, Failure, NoRequirements> {
        Effect(raw: raw.awaitTermination.asVoid)
    }
}
