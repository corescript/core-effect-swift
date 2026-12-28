import Synchronization

/// Fibers managed together inside one scope, as Effect's `FiberSet`.
///
/// A fiber leaves the set when it ends, and closing the scope the set was made in interrupts
/// every fiber still in it. One fiber's success or failure neither interrupts the others nor
/// closes the set, but the first failure of a held fiber fails ``join``.
public final class FiberSet: Sendable {
    private struct State {
        var isClosed = false
        var fibers: [Int: Fiber] = [:]
    }

    private let state = Mutex(State())
    private let failure = Deferred()

    init() {}

    /// An effect that creates an empty set and succeeds with it.
    ///
    /// Closing the current scope closes the set: it interrupts the fibers the set still holds,
    /// as the closing fiber, waits for them, and ends ``join``. A closed set holds nothing.
    public static func make() -> Effect {
        .suspend {
            let set = FiberSet()
            return .acquireRelease(acquire: .succeed(set), release: { _, _ in set.close })
        }
    }

    /// Adds `fiber` to the set at once; the fiber leaves the set when it ends.
    ///
    /// A closed set interrupts `fiber` instead. A held fiber's failure fails ``join`` unless it
    /// is only interruption; with `propagatesInterruption`, any failure does unless the set
    /// itself interrupted the fiber.
    public func addSync(_ fiber: Fiber, propagatesInterruption: Bool = false) {
        let added = state.withLock { state -> Bool? in
            guard !state.isClosed else { return nil }
            return state.fibers.updateValue(fiber, forKey: fiber.id) == nil
        }
        guard let added else {
            fiber.interruptSync(as: FiberCollection.internalFiberID)
            return
        }
        if added { observe(fiber, propagatesInterruption: propagatesInterruption) }
    }

    /// An effect that adds `fiber` to the set, as ``addSync(_:propagatesInterruption:)`` does.
    public func add(_ fiber: Fiber, propagatesInterruption: Bool = false) -> Effect {
        .sync { self.addSync(fiber, propagatesInterruption: propagatesInterruption) }
    }

    /// An effect that starts `effect` on a new fiber in the set and succeeds with the fiber.
    ///
    /// The fiber has no parent, runs with the current context and is in the set before it
    /// starts. By default it starts at once, on the current thread until it first suspends. On
    /// a closed set, `effect` does not run and the result is a fiber that ended interrupted.
    public func run(
        _ effect: Effect,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true
    ) -> Effect {
        Effect(
            .withLoop { loop in
                guard let fiber = self.register() else {
                    return .succeed(FiberCollection.interruptedFiber)
                }
                self.observe(fiber, propagatesInterruption: propagatesInterruption)
                FiberCollection.launch(
                    effect,
                    on: fiber,
                    from: loop,
                    startsImmediately: startsImmediately
                )
                return .succeed(fiber)
            }
        )
    }

    /// An effect that succeeds with the number of fibers in the set.
    public var count: Effect {
        .sync { self.state.withLock { $0.fibers.count } }
    }

    /// An effect that interrupts every fiber in the set and waits for them to end.
    public var clear: Effect {
        .suspend {
            let fibers = self.state.withLock { Array($0.fibers.values) }
            return Fiber.interruptAll(fibers, as: FiberCollection.internalFiberID)
        }
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the set
    /// closes, then succeeds.
    ///
    /// Which failures count is chosen per fiber; see ``addSync(_:propagatesInterruption:)``.
    public var join: Effect {
        failure.awaitValue
    }

    /// An effect that waits until the set is empty or closed.
    public var awaitEmpty: Effect {
        .suspend {
            guard let fiber = self.state.withLock({ $0.fibers.values.first }) else {
                return .void
            }
            return fiber.await.flatMap { _ in self.awaitEmpty }
        }
    }

    private func register() -> Fiber? {
        state.withLock { state -> Fiber? in
            guard !state.isClosed else { return nil }
            let fiber = Fiber(parent: nil)
            state.fibers[fiber.id] = fiber
            return fiber
        }
    }

    private func observe(_ fiber: Fiber, propagatesInterruption: Bool) {
        fiber.addObserver { exit in
            let isOpen = self.state.withLock { state -> Bool in
                guard !state.isClosed else { return false }
                state.fibers[fiber.id] = nil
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
            let fibers = self.state.withLock { state -> [Fiber]? in
                guard !state.isClosed else { return nil }
                state.isClosed = true
                defer { state.fibers = [:] }
                return Array(state.fibers.values)
            }
            guard let fibers else { return .void }
            return Fiber.interruptAll(fibers).andThen(self.failure.complete(with: .void)).asVoid
        }
    }
}
