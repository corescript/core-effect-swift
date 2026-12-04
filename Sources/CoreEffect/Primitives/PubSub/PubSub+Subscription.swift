extension PubSub {
    /// One subscriber's view of a ``PubSub``: the messages published since it subscribed, which
    /// it takes in order.
    ///
    /// Once the subscription has ended, because its scope closed or the pubsub shut down, every
    /// operation interrupts the fiber running it, and waiting takers are interrupted.
    public final class Subscription: Sendable {
        private let pubsub: PubSub
        private let id: Int

        init(pubsub: PubSub, id: Int) {
            self.pubsub = pubsub
            self.id = id
        }

        /// The effect the subscription's scope runs to unsubscribe.
        var unsubscribe: Effect {
            .withFiber { fiber in
                .sync { self.pubsub.update { $0.unsubscribe(self.id, by: fiber.id) } }
            }
        }

        /// An effect that takes the next message, waiting interruptibly while there is none.
        public var take: Effect {
            waitToTake(min: 1, max: 1, batch: false)
        }

        /// An effect that takes every message available as a non-empty `[Any]`, waiting
        /// interruptibly for at least one.
        public var takeAll: Effect {
            waitToTake(min: 1, max: .max, batch: true)
        }

        /// An effect that takes at most `max` messages as `[Any]` without waiting.
        public func take(upTo max: Int) -> Effect {
            .claim {
                let taken = self.pubsub.update { state -> [Box]? in
                    guard state.remaining(self.id) != nil else { return nil }
                    return state.take(self.id, max: Swift.max(0, max))
                }
                guard let taken else { return .interrupt }
                return .succeed(taken.map(\.value))
            }
        }

        /// An effect that takes between `min` and `max` messages as `[Any]`, waiting
        /// interruptibly until `min` of them are available.
        ///
        /// It waits for at most the pubsub's capacity at once; a larger `min` is gathered over
        /// several waits, and an interruption between them drops what was gathered, as in Effect.
        /// A `max` below `min` succeeds with no messages at once, as Effect's `takeBetween` does.
        public func take(min: Int, max: Int) -> Effect {
            guard min > 0 else { return take(upTo: max) }
            guard max >= min else { return .succeed([Any]()) }
            let capacity = pubsub.capacity
            guard min > capacity else { return waitToTake(min: min, max: max, batch: true) }
            return waitToTake(min: capacity, max: max, batch: true).flatMap { taken in
                let taken = Box(taken)
                let count = try taken.unbox(as: [Any].self).count
                return self.take(min: min - count, max: max - count).map { rest in
                    try taken.unbox(as: [Any].self) + Box(rest).unbox(as: [Any].self)
                }
            }
        }

        private func waitToTake(min: Int, max: Int, batch: Bool) -> Effect {
            .admission(
                { resume in
                    self.pubsub.update { state in
                        guard let remaining = state.remaining(self.id) else {
                            return .ready(.interrupt)
                        }
                        if remaining >= Swift.min(min, state.capacity) {
                            let taken = state.take(self.id, max: max)
                            return .ready(.succeed(batch ? taken.map(\.value) : taken[0].value))
                        }
                        let request = PubSubState.TakeRequest(
                            subscriber: self.id,
                            min: min,
                            max: max,
                            batch: batch
                        )
                        return .waiting(state.takers.append(request, resume))
                    }
                },
                cancel: { taker in
                    self.pubsub.update { $0.cancelTaker(taker, subscriber: self.id) }
                }
            )
        }

        /// An effect that takes the next message without waiting and succeeds with it as an
        /// `Optional<Any>`, `nil` when there is none.
        public var poll: Effect {
            take(upTo: 1).map { taken in (taken as? [Any])?.first as Any }
        }

        /// An effect that succeeds with the number of messages left to take.
        public var count: Effect {
            .suspend {
                guard let remaining = self.pubsub.update({ $0.remaining(self.id) }) else {
                    return .interrupt
                }
                return .succeed(remaining)
            }
        }
    }
}
