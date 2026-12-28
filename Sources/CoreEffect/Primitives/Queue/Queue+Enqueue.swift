extension Queue {
    /// Offers `item` at once and returns whether the queue accepted it.
    ///
    /// A full suspending queue and a queue that has ended reject it.
    public func offerSync(_ item: Any) -> Bool {
        let item = Box(item)
        return update { $0.offer(item) == .accepted }
    }

    /// An effect that offers `item` and succeeds with whether the queue accepted it.
    ///
    /// A full suspending queue makes the offer wait, interruptibly, for room; an interrupted
    /// offer does not enqueue its item. A queue that has ended rejects it.
    public func offer(_ item: Any) -> Effect {
        let item = Box(item)
        guard strategy == .suspend else { return .sync { self.offerSync(item.value) } }
        return .claimableAdmission(
            { waker in
                self.update { state in
                    switch state.offer(item) {
                    case .accepted: .ready(.succeed(true))
                    case .rejected: .ready(.succeed(false))
                    case .full:
                        .waiting(state.offers.append(.init(items: [item], batch: false), waker))
                    }
                }
            },
            cancel: { id in self.update { $0.cancelOffer(id) } }
        )
    }

    /// Offers `items` in order at once and returns those the queue did not accept, as `[Any]`.
    public func offerAllSync(_ items: [Any]) -> [Any] {
        let items = items.map(Box.init)
        return update { state in
            let (rejected, waiting) = state.offerAll(items)
            return rejected + waiting
        }
        .map(\.value)
    }

    /// An effect that offers `items` in order and succeeds with those the queue did not accept,
    /// as `[Any]`.
    ///
    /// A dropping queue rejects what does not fit; a sliding or unbounded queue accepts
    /// everything. A suspending queue buffers what fits and waits, interruptibly, until it has
    /// taken the rest, which interruption withdraws. A queue that has ended rejects them all.
    public func offerAll(_ items: [Any]) -> Effect {
        let items = items.map(Box.init)
        return .claimableAdmission(
            { waker in
                self.update { state in
                    let (rejected, waiting) = state.offerAll(items)
                    guard !waiting.isEmpty else {
                        return .ready(.succeed(rejected.map(\.value)))
                    }
                    return .waiting(state.offers.append(.init(items: waiting, batch: true), waker))
                }
            },
            cancel: { id in self.update { $0.cancelOffer(id) } }
        )
    }

    /// Ends the queue with ``Cause/Done`` at once; returns whether it was open.
    public func endSync() -> Bool {
        failCauseSync(.failure(Cause.Done()))
    }

    /// An effect that ends the queue with ``Cause/Done`` and succeeds with whether it was open.
    ///
    /// Takers drain what is buffered and what waiting offers hold; then every take fails with
    /// `Done`.
    public var end: Effect {
        failCause(.failure(Cause.Done()))
    }

    /// An effect that ends the queue with the typed failure `error` and succeeds with whether it
    /// was open.
    public func fail(_ error: Any) -> Effect {
        failCause(.failure(error))
    }

    /// Ends the queue with `cause` at once; returns whether it was open.
    ///
    /// The queue accepts no more offers. Takers drain what is buffered and what waiting offers
    /// hold, after which every take fails with `cause`.
    public func failCauseSync(_ cause: Cause) -> Bool {
        update { $0.end(cause) }
    }

    /// An effect that ends the queue with `cause`, as ``failCauseSync(_:)`` does, and succeeds
    /// with whether it was open.
    public func failCause(_ cause: Cause) -> Effect {
        .sync { self.failCauseSync(cause) }
    }

    /// An effect that ends the queue with an interruption by the current fiber, letting takers
    /// drain it first, and succeeds with whether it was open.
    public var interrupt: Effect {
        .withFiber { fiber in self.failCause(.interruption(fiberID: fiber.id)) }
    }

    /// Shuts the queue down at once; returns whether it was not already done.
    ///
    /// Buffered items are discarded, waiting offers succeed as rejected, and every waiting and
    /// later take fails with the ending cause if the queue was ending, otherwise with an
    /// interruption.
    public func shutdownSync() -> Bool {
        update { $0.shutdown() }
    }

    /// An effect that shuts the queue down, as ``shutdownSync()`` does, and succeeds with whether
    /// it was not already done.
    public var shutdown: Effect {
        .sync { self.shutdownSync() }
    }
}
