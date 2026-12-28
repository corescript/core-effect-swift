import CoreEffect

/// One subscriber's view of a ``PubSub``: the messages published since it subscribed, which it
/// takes in order.
///
/// ``PubSub/subscribe()`` makes one for the current scope. Once the subscription has ended,
/// because its scope closed or the pubsub shut down, every operation interrupts the fiber
/// running it, and waiting takers are interrupted.
public final class Subscription<Element: Sendable>: Sendable {
    let raw: CoreEffect.PubSub.Subscription

    init(raw: CoreEffect.PubSub.Subscription) {
        self.raw = raw
    }

    /// An effect that takes the next message, waiting interruptibly while there is none.
    public var take: Effect<Element, Never, NoRequirements> {
        typed(raw.take, as: Element.self)
    }

    /// An effect that takes every message available, at least one, waiting interruptibly for
    /// one.
    public var takeAll: Effect<[Element], Never, NoRequirements> {
        Effect(raw: raw.takeAll.map(typedArray(Element.self)))
    }

    /// An effect that takes at most `max` messages without waiting.
    public func take(upTo max: Int) -> Effect<[Element], Never, NoRequirements> {
        Effect(raw: raw.take(upTo: max).map(typedArray(Element.self)))
    }

    /// An effect that takes between `min` and `max` messages, waiting interruptibly until `min`
    /// of them are available.
    ///
    /// It waits for at most the pubsub's capacity at once; a larger `min` is gathered over
    /// several waits, and an interruption between them drops what was gathered, as in Effect.
    /// A `max` below `min` succeeds with no messages at once, as Effect's `takeBetween` does.
    public func take(min: Int, max: Int) -> Effect<[Element], Never, NoRequirements> {
        Effect(raw: raw.take(min: min, max: max).map(typedArray(Element.self)))
    }

    /// An effect that takes the next message without waiting, or succeeds with `nil` when there
    /// is none.
    public var poll: Effect<Element?, Never, NoRequirements> {
        Effect(raw: raw.poll.map(typedOptional(Element.self)))
    }

    /// An effect that succeeds with the number of messages left to take.
    public var count: Effect<Int, Never, NoRequirements> {
        typed(raw.count, as: Int.self)
    }
}
