extension Queue {
    /// An effect that takes the oldest item, waiting interruptibly while the queue is empty.
    ///
    /// Once the queue has ended and is drained, it fails with the ending cause: ``Cause/Done``
    /// after ``end``, the cause given to ``failCause(_:)``, or an interruption after
    /// ``shutdown``.
    public var take: Effect {
        waitToTake(min: 1, max: 1, batch: false)
    }

    /// An effect that takes every buffered item as a non-empty `[Any]`, waiting interruptibly
    /// for at least one.
    public var takeAll: Effect {
        waitToTake(min: 1, max: .max, batch: true)
    }

    /// An effect that takes at most `max` items as `[Any]`, waiting interruptibly until at least
    /// `min` of them (at most the capacity) are buffered.
    ///
    /// A queue that has ended yields what is left without waiting for `min`. A `min` or `max` of
    /// `0` or less succeeds with no items at once. A `max` below `min` still waits for `min`
    /// items, then takes `max` of them, as Effect's `takeBetween` does.
    public func take(min: Int, max: Int) -> Effect {
        guard min > 0, max > 0 else {
            return .suspend {
                guard let cause = self.update({ $0.doneCause }) else {
                    return .succeed([Any]())
                }
                return .failCause(cause)
            }
        }
        return waitToTake(min: min, max: max, batch: true)
    }

    private func waitToTake(min: Int, max: Int, batch: Bool) -> Effect {
        .admission(
            { resume in
                self.update { state in
                    if let cause = state.doneCause { return .ready(.failCause(cause)) }
                    if let taken = state.take(min: min, max: max) {
                        return .ready(.succeed(batch ? taken.map(\.value) : taken[0].value))
                    }
                    let request = QueueState.TakeRequest(min: min, max: max, batch: batch)
                    return .waiting(state.takers.append(request, resume))
                }
            },
            cancel: { id in self.update { $0.cancelTaker(id) } }
        )
    }

    /// Takes the oldest item at once, or returns `nil` when none is buffered or the queue is
    /// done.
    public func pollSync() -> Any? {
        let taken = update { state -> Box? in
            guard state.doneCause == nil else { return nil }
            return state.takeAvailable(max: 1).first
        }
        return taken?.value
    }

    /// An effect that takes the oldest item without waiting and succeeds with it as an
    /// `Optional<Any>`, `nil` when none is buffered or the queue is done.
    public var poll: Effect {
        .sync { self.pollSync() as Any }
    }

    /// An effect that succeeds with the oldest item without taking it, waiting interruptibly
    /// while the queue is empty; once the queue is done, it fails as ``take`` does.
    public var peek: Effect {
        .admission(
            { resume in
                self.update { state in
                    if let cause = state.doneCause { return .ready(.failCause(cause)) }
                    if let first = state.items.first { return .ready(.succeed(first.value)) }
                    return .waiting(state.peekers.append((), resume))
                }
            },
            cancel: { id in self.update { _ = $0.peekers.remove(id) } }
        )
    }

    /// An effect that takes every buffered item without waiting and succeeds with them as
    /// `[Any]`, admitting waiting offers into the room it makes.
    ///
    /// Once the queue is done, it succeeds with no items if it ended with ``Cause/Done`` and
    /// fails with the ending cause otherwise.
    public var clear: Effect {
        .claim {
            let outcome = self.update { state -> Result<[Box], Cause> in
                if let cause = state.doneCause { return .failure(cause) }
                return .success(state.takeAvailable())
            }
            switch outcome {
            case .success(let items): return .succeed(items.map(\.value))
            case .failure(let cause): return Queue.termination(cause).as([Any]())
            }
        }
    }

    /// An effect that waits, interruptibly, until the queue is done: ended and drained, or shut
    /// down.
    ///
    /// It succeeds when the queue ended with ``Cause/Done`` and fails with the ending cause
    /// otherwise.
    public var awaitTermination: Effect {
        .admission(
            { resume in
                self.update { state in
                    if let cause = state.doneCause { return .ready(Queue.termination(cause)) }
                    return .waiting(state.awaiters.append((), resume))
                }
            },
            cancel: { id in self.update { _ = $0.awaiters.remove(id) } }
        )
    }
}
