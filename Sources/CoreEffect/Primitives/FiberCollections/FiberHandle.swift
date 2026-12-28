import Synchronization

/// At most one fiber managed inside a scope, as Effect's `FiberHandle`.
///
/// Setting the handle interrupts the fiber it held, unless the set asks for `onlyIfMissing`. A
/// fiber leaves the handle when it ends, and closing the scope the handle was made in interrupts
/// every fiber the handle still owns, replaced fibers that are still being interrupted included.
public final class FiberHandle: Sendable {
    private struct State {
        var isClosed = false
        var current: Fiber?
        /// Every fiber the handle owns: the current one and replaced ones still being interrupted.
        var owned: [Int: Fiber] = [:]
    }

    private enum Registration: Sendable {
        case closed
        case taken
        case alreadyHeld
        case installed(Fiber, replacing: Fiber?)
    }

    private let state = Mutex(State())
    private let failure = Deferred()

    init() {}

    /// An effect that creates an empty handle and succeeds with it.
    ///
    /// Closing the current scope closes the handle: it interrupts every fiber the handle owns,
    /// waits for them, and ends ``join``. A closed handle holds nothing.
    public static func make() -> Effect {
        .suspend {
            let handle = FiberHandle()
            return .acquireRelease(acquire: .succeed(handle), release: { _, _ in handle.close })
        }
    }

    /// Puts `fiber` in the handle at once, interrupting the fiber it held; the fiber leaves the
    /// handle when it ends.
    ///
    /// Setting the fiber the handle already holds changes nothing. With `onlyIfMissing`, a
    /// handle that holds another fiber keeps it and `fiber` is interrupted instead, as it is on a
    /// closed handle. A held fiber's failure fails ``join`` unless it is only interruption; with
    /// `propagatesInterruption`, any failure does unless the handle itself interrupted the fiber.
    public func setSync(
        _ fiber: Fiber,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) {
        switch install(fiber, onlyIfMissing: onlyIfMissing) {
        case .closed, .taken:
            fiber.interruptSync(as: FiberCollection.internalFiberID)
        case .alreadyHeld:
            break
        case .installed(_, let previous):
            previous?.interruptSync(as: FiberCollection.internalFiberID)
            observe(fiber, propagatesInterruption: propagatesInterruption)
        }
    }

    /// An effect that puts `fiber` in the handle, as
    /// ``setSync(_:onlyIfMissing:propagatesInterruption:)`` does.
    public func set(
        _ fiber: Fiber,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) -> Effect {
        .sync {
            self.setSync(
                fiber,
                onlyIfMissing: onlyIfMissing,
                propagatesInterruption: propagatesInterruption
            )
        }
    }

    /// An effect that starts `effect` on a new fiber in the handle, interrupting the fiber it
    /// held, and succeeds with the new fiber.
    ///
    /// The fiber has no parent, runs with the current context and is in the handle before it
    /// starts, so concurrent runs with `onlyIfMissing` start at most one fiber. By default it
    /// starts at once, on the current thread until it first suspends. With `onlyIfMissing`, a
    /// handle that holds a fiber keeps it, `effect` does not run and the result is a fiber that
    /// ended interrupted. On a closed handle, the current fiber is interrupted.
    public func run(
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Effect
    ) -> Effect {
        Effect(
            .withLoop { loop in
                switch self.install(nil, onlyIfMissing: onlyIfMissing) {
                case .closed:
                    return .interrupt
                case .taken, .alreadyHeld:
                    return .succeed(FiberCollection.interruptedFiber)
                case .installed(let fiber, let previous):
                    previous?.interruptSync(as: FiberCollection.internalFiberID)
                    self.observe(fiber, propagatesInterruption: propagatesInterruption)
                    FiberCollection.launch(
                        effect,
                        on: fiber,
                        from: loop,
                        startsImmediately: startsImmediately
                    )
                    return .succeed(fiber)
                }
            }
        )
    }

    /// An effect that succeeds with the fiber in the handle as an `Optional<Fiber>`, `nil` when
    /// it holds none.
    public var current: Effect {
        .sync { self.state.withLock { $0.current } as Any }
    }

    /// An effect that interrupts the fiber in the handle, if any, and waits for it to end.
    ///
    /// Only the wait is interruptible. A fiber put in the handle meanwhile stays.
    public var clear: Effect {
        .uninterruptibleMask { restore in
            guard let fiber = self.state.withLock({ $0.current }) else { return .void }
            return restore(fiber.interrupt(as: FiberCollection.internalFiberID))
                .andThen(.sync { self.vacate(fiber) })
        }
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the handle
    /// closes, then succeeds.
    ///
    /// Which failures count is chosen per fiber; see
    /// ``setSync(_:onlyIfMissing:propagatesInterruption:)``.
    public var join: Effect {
        failure.awaitValue
    }

    /// An effect that waits until the fiber in the handle, if any, ends.
    public var awaitEmpty: Effect {
        .suspend {
            guard let fiber = self.state.withLock({ $0.current }) else { return .void }
            return fiber.await.asVoid
        }
    }

    /// Empties the handle if it still holds `fiber`.
    private func vacate(_ fiber: Fiber) {
        state.withLock { state in
            if state.current === fiber { state.current = nil }
        }
    }

    private func install(_ given: Fiber?, onlyIfMissing: Bool) -> Registration {
        state.withLock { state -> Registration in
            guard !state.isClosed else { return .closed }
            let previous = state.current
            if let previous {
                if previous === given { return .alreadyHeld }
                if onlyIfMissing { return .taken }
            }
            let fiber = given ?? Fiber(parent: nil)
            state.current = fiber
            state.owned[fiber.id] = fiber
            return .installed(fiber, replacing: previous)
        }
    }

    // Unlike FiberSet and FiberMap, as in Effect, a fiber that ends while the handle closes
    // still fails `join`.
    private func observe(_ fiber: Fiber, propagatesInterruption: Bool) {
        fiber.addObserver { exit in
            self.state.withLock { state in
                guard !state.isClosed else { return }
                state.owned[fiber.id] = nil
                if state.current === fiber { state.current = nil }
            }
            guard FiberCollection.failsJoin(exit, propagatesInterruption: propagatesInterruption)
            else { return }
            _ = self.failure.completeSync(with: exit)
        }
    }

    private var close: Effect {
        .suspend {
            let owned = self.state.withLock { state -> [Fiber]? in
                guard !state.isClosed else { return nil }
                let owned = Array(state.owned.values)
                state = State(isClosed: true)
                return owned
            }
            guard let owned else { return .void }
            return Fiber.interruptAll(owned, as: FiberCollection.internalFiberID)
                .andThen(self.failure.complete(with: .void)).asVoid
        }
    }
}
