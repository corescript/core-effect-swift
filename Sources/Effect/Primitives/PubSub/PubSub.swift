import CoreEffect

/// A broadcast channel: every subscriber receives each message published after it subscribed,
/// in order, as in Effect's `PubSub`.
///
/// A bounded pubsub keeps a message until every subscriber has taken it and applies its
/// strategy when the slowest subscriber falls `capacity` messages behind; with no subscribers,
/// published messages are discarded. Subscriptions are scoped: closing the scope unsubscribes.
/// Waiting publishers and subscribers are interruptible and lose nothing.
public final class PubSub<Element: Sendable>: Sendable {
    let raw: CoreEffect.PubSub

    /// Creates a pubsub buffering at most `capacity` messages, at least one, which applies
    /// `strategy` while it is full.
    public init(capacity: Int = .max, strategy: Queue<Element, Never>.Strategy = .suspend) {
        raw = CoreEffect.PubSub(capacity: capacity, strategy: strategy.raw)
    }

    /// An effect that creates a pubsub buffering at most `capacity` messages, which applies
    /// `strategy` while it is full.
    public static func make(
        capacity: Int = .max,
        strategy: Queue<Element, Never>.Strategy = .suspend
    ) -> Effect<PubSub, Never, NoRequirements> {
        .sync { PubSub(capacity: capacity, strategy: strategy) }
    }

    /// An effect that creates a pubsub whose publishers wait while it is full.
    public static func bounded(capacity: Int) -> Effect<PubSub, Never, NoRequirements> {
        make(capacity: capacity)
    }

    /// An effect that creates a pubsub without a capacity.
    public static func unbounded() -> Effect<PubSub, Never, NoRequirements> {
        make()
    }

    /// An effect that creates a pubsub that drops the messages published while it is full.
    public static func dropping(capacity: Int) -> Effect<PubSub, Never, NoRequirements> {
        make(capacity: capacity, strategy: .dropping)
    }

    /// An effect that creates a pubsub that drops its oldest message to make room for a new one.
    public static func sliding(capacity: Int) -> Effect<PubSub, Never, NoRequirements> {
        make(capacity: capacity, strategy: .sliding)
    }

    /// The most messages the pubsub buffers; `Int.max` when it is unbounded.
    public var capacity: Int { raw.capacity }

    /// What the pubsub does with a message published while it is full.
    public var strategy: Queue<Element, Never>.Strategy { .init(raw: raw.strategy) }

    /// The number of messages buffered, read at once; `0` once the pubsub is shut down.
    public func countSync() -> Int {
        raw.countSync()
    }

    /// An effect that succeeds with the number of messages buffered.
    public var count: Effect<Int, Never, NoRequirements> {
        typed(raw.count, as: Int.self)
    }

    /// An effect that succeeds with whether no message is buffered.
    public var isEmpty: Effect<Bool, Never, NoRequirements> {
        typed(raw.isEmpty, as: Bool.self)
    }

    /// An effect that succeeds with whether the pubsub buffers `capacity` messages.
    public var isFull: Effect<Bool, Never, NoRequirements> {
        typed(raw.isFull, as: Bool.self)
    }

    /// Whether the pubsub has been shut down, read at once.
    public var isShutdown: Bool { raw.isShutdown }

    /// Publishes `message` at once and returns whether it was published; a full suspending
    /// pubsub and a shut-down one reject it.
    public func publishSync(_ message: Element) -> Bool {
        raw.publishSync(message)
    }

    /// An effect that publishes `message` and succeeds with whether it was published.
    ///
    /// A full suspending pubsub makes the publisher wait, interruptibly, for room; an interrupted
    /// publisher never publishes. Shutting the pubsub down interrupts waiting publishers.
    public func publish(_ message: Element) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.publish(message), as: Bool.self)
    }

    /// An effect that publishes `messages` in order and succeeds with whether all of them were
    /// published.
    ///
    /// A suspending pubsub publishes what fits and waits, interruptibly, until it has published
    /// the rest, which interruption withdraws.
    public func publishAll(
        _ messages: some Sequence<Element>
    ) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.publishAll(messages.map { $0 as Any }), as: Bool.self)
    }

    /// A scoped effect that subscribes to the pubsub and succeeds with the ``Subscription``;
    /// closing the scope unsubscribes.
    ///
    /// A subscription made after the pubsub is shut down is already ended.
    public func subscribe() -> ScopedEffect<Subscription<Element>, Never, NoRequirements> {
        ScopedEffect(
            raw: raw.subscribe().map { subscription in
                Subscription<Element>(
                    raw: try unbox(subscription, as: CoreEffect.PubSub.Subscription.self)
                )
            }
        )
    }

    /// An effect that shuts the pubsub down: it ends every subscription, interrupting its waiting
    /// takers, interrupts waiting publishers and makes later publishing fail.
    public var shutdown: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.shutdown.asVoid)
    }

    /// An effect that waits, interruptibly, until the pubsub is shut down.
    public var awaitShutdown: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.awaitShutdown.asVoid)
    }
}
