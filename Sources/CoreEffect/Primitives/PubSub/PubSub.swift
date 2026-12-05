import Synchronization

/// A broadcast channel: every subscriber receives each message published after it subscribed,
/// in order, as in Effect's `PubSub`.
///
/// A bounded pubsub keeps a message until every subscriber has taken it and applies its
/// ``Queue/Strategy`` when the slowest subscriber falls `capacity` messages behind; with no
/// subscribers, published messages are discarded. Subscriptions are scoped: closing the scope
/// unsubscribes. Waiting publishers and subscribers are interruptible and lose nothing.
public final class PubSub: Sendable {
    /// The most messages the pubsub buffers; `Int.max` when it is unbounded.
    public let capacity: Int
    /// What the pubsub does with a message published while it is full.
    public let strategy: Queue.Strategy

    let state: Mutex<PubSubState>
    private let shutdownHook = Deferred()

    /// Creates a pubsub buffering at most `capacity` messages, at least one.
    public init(capacity: Int = .max, strategy: Queue.Strategy = .suspend) {
        self.capacity = max(1, capacity)
        self.strategy = strategy
        state = Mutex(PubSubState(capacity: self.capacity, strategy: strategy))
    }

    /// An effect that creates a pubsub buffering at most `capacity` messages.
    public static func make(capacity: Int = .max, strategy: Queue.Strategy = .suspend) -> Effect {
        .sync { PubSub(capacity: capacity, strategy: strategy) }
    }

    /// An effect that creates a pubsub whose publishers wait while it is full.
    public static func bounded(capacity: Int) -> Effect {
        make(capacity: capacity)
    }

    /// An effect that creates a pubsub without a capacity.
    public static func unbounded() -> Effect {
        make()
    }

    /// An effect that creates a pubsub that drops the messages published while it is full.
    public static func dropping(capacity: Int) -> Effect {
        make(capacity: capacity, strategy: .dropping)
    }

    /// An effect that creates a pubsub that drops its oldest message to make room for a new one.
    public static func sliding(capacity: Int) -> Effect {
        make(capacity: capacity, strategy: .sliding)
    }

    func update<Result: Sendable>(_ change: (inout PubSubState) -> Result) -> Result {
        let (result, wakeups) = state.withLock { state in
            let result = change(&state)
            return (result, state.wakeups.take())
        }
        wakeups.run { id in
            .claim {
                switch self.update({ $0.consume(id) }) {
                case .finish(let effect): effect
                case .wait(let request):
                    Subscription(pubsub: self, id: request.subscriber)
                        .waitToTake(min: request.min, max: request.max, batch: request.batch)
                }
            }
        }
        return result
    }

    // MARK: Queries

    /// The number of messages buffered, read at once; `0` once the pubsub is shut down.
    public func countSync() -> Int {
        state.withLock { $0.size }
    }

    /// An effect that succeeds with the number of messages buffered.
    public var count: Effect {
        .sync { self.countSync() }
    }

    /// An effect that succeeds with whether no message is buffered.
    public var isEmpty: Effect {
        .sync { self.countSync() == 0 }
    }

    /// An effect that succeeds with whether the pubsub buffers `capacity` messages.
    public var isFull: Effect {
        .sync { self.countSync() == self.capacity }
    }

    /// Whether the pubsub has been shut down, read at once.
    public var isShutdown: Bool {
        state.withLock { $0.isShutdown }
    }

    // MARK: Publishing

    /// Publishes `message` at once and returns whether it was published; a full suspending
    /// pubsub and a shut-down one reject it.
    public func publishSync(_ message: Any) -> Bool {
        let message = Box(message)
        return update { $0.publish(message) == .accepted }
    }

    /// An effect that publishes `message` and succeeds with whether it was published.
    ///
    /// A full suspending pubsub makes the publisher wait, interruptibly, for room; an interrupted
    /// publisher never publishes. Shutting the pubsub down interrupts waiting publishers.
    public func publish(_ message: Any) -> Effect {
        let message = Box(message)
        return .claimableAdmission(
            { waker in
                self.update { state in
                    switch state.publish(message) {
                    case .accepted: .ready(.succeed(true))
                    case .rejected: .ready(.succeed(false))
                    case .full: .waiting(state.publishers.append(Self.buffer([message]), waker))
                    }
                }
            },
            cancel: { id in self.update { _ = $0.publishers.remove(id) } }
        )
    }

    /// An effect that publishes `messages` in order and succeeds with whether all of them were
    /// published.
    ///
    /// A suspending pubsub publishes what fits and waits, interruptibly, until it has published
    /// the rest, which interruption withdraws.
    public func publishAll(_ messages: [Any]) -> Effect {
        let messages = messages.map(Box.init)
        return .claimableAdmission(
            { waker in
                self.update { state in
                    let (published, waiting) = state.publishAll(messages)
                    guard !waiting.isEmpty else { return .ready(.succeed(published)) }
                    return .waiting(state.publishers.append(Self.buffer(waiting), waker))
                }
            },
            cancel: { id in self.update { _ = $0.publishers.remove(id) } }
        )
    }

    private static func buffer(_ messages: [Box]) -> FIFOBuffer<Box> {
        var buffer = FIFOBuffer<Box>()
        buffer.append(contentsOf: messages)
        return buffer
    }

    // MARK: Lifetime

    /// An effect that subscribes to the pubsub for the current scope and succeeds with the
    /// ``Subscription``.
    ///
    /// Closing the scope unsubscribes; outside a scope the effect dies with a
    /// ``MissingServiceDefect``. A subscription made after the pubsub is shut down is already
    /// ended.
    public func subscribe() -> Effect {
        Effect.scope.flatMap { scope in
            let scope = try Box(scope).unbox(as: Scope.self)
            let subscription = Subscription(pubsub: self, id: self.update { $0.subscribe() })
            return scope.addFinalizer(subscription.unsubscribe).as(subscription)
        }
        .uninterruptible
    }

    /// An effect that shuts the pubsub down: it ends every subscription, interrupting its waiting
    /// takers, interrupts waiting publishers and makes later publishing fail.
    public var shutdown: Effect {
        Effect.withFiber { fiber in
            .sync {
                if self.update({ $0.shutdown(by: fiber.id) }) {
                    _ = self.shutdownHook.completeSync(with: .void)
                }
                return ()
            }
        }
        .uninterruptible
    }

    /// An effect that waits, interruptibly, until the pubsub is shut down.
    public var awaitShutdown: Effect {
        shutdownHook.awaitValue
    }
}
