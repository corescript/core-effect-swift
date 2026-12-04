import Synchronization

/// Fibers managed by key inside one scope, as Effect's `FiberMap`.
///
/// Each key holds at most one fiber: setting a key that holds another fiber interrupts that
/// one, unless the set asks for `onlyIfMissing`. A fiber leaves the map when it ends, and closing
/// the scope the map was made in interrupts every fiber the map still owns, replaced fibers that
/// are still being interrupted included. Keys are any `Hashable & Sendable` values.
public final class FiberMap: Sendable {
    struct State {
        var isClosed = false
        var fibers: [AnyHashable: Fiber] = [:]
        /// Every fiber the map owns: the keyed ones and replaced ones still being interrupted.
        var owned: [Int: Fiber] = [:]
    }

    private enum Registration: Sendable {
        case closed
        case keyTaken
        case alreadyHeld
        case installed(Fiber, replacing: Fiber?)
    }

    let state = Mutex(State())
    let failure = Deferred()

    init() {}

    /// An effect that creates an empty map and succeeds with it.
    ///
    /// Closing the current scope closes the map: it interrupts every fiber the map owns, as the
    /// closing fiber, waits for them, and ends ``join``. A closed map holds nothing.
    public static func make() -> Effect {
        .suspend {
            let map = FiberMap()
            return .acquireRelease(acquire: .succeed(map), release: { _, _ in map.close })
        }
    }

    /// Puts `fiber` under `key` at once, interrupting the fiber the key held; the fiber leaves
    /// the map when it ends.
    ///
    /// Setting the fiber the key already holds changes nothing. With `onlyIfMissing`, a key that
    /// holds another fiber keeps it and `fiber` is interrupted instead, as it is on a closed map.
    /// A held fiber's failure fails ``join`` unless it is only interruption; with
    /// `propagatesInterruption`, any failure does unless the map itself interrupted the fiber.
    public func setSync(
        _ fiber: Fiber,
        forKey key: some Hashable & Sendable,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) {
        switch install(fiber, forKey: key, onlyIfMissing: onlyIfMissing) {
        case .closed, .keyTaken:
            fiber.interruptSync(as: FiberCollection.internalFiberID)
        case .alreadyHeld:
            break
        case .installed(_, let previous):
            previous?.interruptSync(as: FiberCollection.internalFiberID)
            observe(fiber, forKey: key, propagatesInterruption: propagatesInterruption)
        }
    }

    /// An effect that puts `fiber` under `key`, as
    /// ``setSync(_:forKey:onlyIfMissing:propagatesInterruption:)`` does.
    public func set(
        _ fiber: Fiber,
        forKey key: some Hashable & Sendable,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) -> Effect {
        .sync {
            self.setSync(
                fiber,
                forKey: key,
                onlyIfMissing: onlyIfMissing,
                propagatesInterruption: propagatesInterruption
            )
        }
    }

    /// An effect that starts `effect` on a new fiber under `key`, interrupting the fiber the key
    /// held, and succeeds with the new fiber.
    ///
    /// The fiber has no parent, runs with the current context and is in the map before it
    /// starts, so concurrent runs with `onlyIfMissing` start at most one fiber per key. By
    /// default it starts at once, on the current thread until it first suspends. With
    /// `onlyIfMissing`, a key that holds a fiber keeps it, `effect` does not run and the result
    /// is a fiber that ended interrupted. On a closed map, the current fiber is interrupted.
    public func run(
        forKey key: some Hashable & Sendable,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Effect
    ) -> Effect {
        Effect(
            .withLoop { loop in
                switch self.install(nil, forKey: key, onlyIfMissing: onlyIfMissing) {
                case .closed:
                    return .interrupt
                case .keyTaken, .alreadyHeld:
                    return .succeed(FiberCollection.interruptedFiber)
                case .installed(let fiber, let previous):
                    previous?.interruptSync(as: FiberCollection.internalFiberID)
                    self.observe(fiber, forKey: key, propagatesInterruption: propagatesInterruption)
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

    /// Puts `given`, or a new fiber when it is `nil`, under `key`, unless the map is closed or
    /// `onlyIfMissing` finds the key taken.
    private func install(
        _ given: Fiber?,
        forKey key: some Hashable & Sendable,
        onlyIfMissing: Bool
    ) -> Registration {
        state.withLock { state -> Registration in
            guard !state.isClosed else { return .closed }
            let key = AnyHashable(key)
            let previous = state.fibers[key]
            if let previous {
                if previous === given { return .alreadyHeld }
                if onlyIfMissing { return .keyTaken }
            }
            let fiber = given ?? Fiber(parent: nil)
            state.fibers[key] = fiber
            state.owned[fiber.id] = fiber
            return .installed(fiber, replacing: previous)
        }
    }

    private func observe(
        _ fiber: Fiber,
        forKey key: some Hashable & Sendable,
        propagatesInterruption: Bool
    ) {
        fiber.addObserver { exit in
            let isOpen = self.state.withLock { state -> Bool in
                guard !state.isClosed else { return false }
                state.owned[fiber.id] = nil
                let key = AnyHashable(key)
                if state.fibers[key] === fiber { state.fibers[key] = nil }
                return true
            }
            guard isOpen,
                FiberCollection.failsJoin(exit, propagatesInterruption: propagatesInterruption)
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
            return Fiber.interruptAll(owned).andThen(self.failure.complete(with: .void)).asVoid
        }
    }
}
