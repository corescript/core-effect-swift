import Synchronization

/// A mutable cell whose updates run one at a time, so an update may itself be an effect: Effect's
/// `SynchronizedRef`.
///
/// Every update holds a one-permit ``Semaphore`` while it computes the new value, so updates
/// queue fairly behind each other and an effectful update sees no concurrent change. Reads do not
/// wait. An update that fails or is interrupted leaves the value unchanged.
public final class SynchronizedRef: Sendable {
    private let cell: Mutex<Box>
    private let semaphore = Semaphore(permits: 1)

    /// Creates a cell holding `initialValue`.
    public init(_ initialValue: Any) {
        cell = Mutex(Box(initialValue))
    }

    /// An effect that creates a cell holding `initialValue`.
    public static func make(_ initialValue: Any) -> Effect {
        let initialValue = Box(initialValue)
        return .sync { SynchronizedRef(initialValue.value) }
    }

    /// The current value, read at once without waiting for updates in progress.
    public func getSync() -> Any {
        cell.withLock { $0.value }
    }

    /// An effect that succeeds with the current value.
    public var get: Effect {
        .sync { self.getSync() }
    }

    /// The result an update succeeds with and the value it stores, `nil` to keep the current one.
    struct Transition: Sendable {
        let result: Box
        let next: Box?

        init(_ result: Any, _ next: Any?) {
            self.result = Box(result)
            self.next = next.map(Box.init)
        }
    }

    /// An effect that, holding the update permit, runs the effect `step` builds from the current
    /// value, stores the value its ``Transition`` gives and succeeds with its result.
    func transact(_ step: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        semaphore.withPermit(
            Effect.suspend { try step(self.getSync()) }.map { transition in
                let transition = try Box(transition).unbox(as: Transition.self)
                if let next = transition.next { self.cell.withLock { $0 = next } }
                return transition.result.value
            }
        )
    }

    /// An effect that runs `transform` on the current value, holding the update permit, and
    /// succeeds with the result of the ``Transition`` it returns.
    func transact(sync transform: @escaping @Sendable (Any) throws -> Transition) -> Effect {
        transact { value in .succeed(try transform(value)) }
    }

    /// An effect that replaces the value.
    public func set(_ value: Any) -> Effect {
        let value = Box(value)
        return transact(sync: { _ in Transition((), value.value) })
    }

    /// An effect that replaces the value and succeeds with the previous one.
    public func getAndSet(_ value: Any) -> Effect {
        let value = Box(value)
        return transact(sync: { previous in Transition(previous, value.value) })
    }

    /// An effect that replaces the value and succeeds with the new one.
    public func setAndGet(_ value: Any) -> Effect {
        let value = Box(value)
        return transact(sync: { _ in Transition(value.value, value.value) })
    }

    /// An effect that replaces the value with `transform` of it.
    public func update(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        transact(sync: { Transition((), try transform($0)) })
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the new value.
    public func updateAndGet(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        transact(sync: { value in
            let next = try transform(value)
            return Transition(next, next)
        })
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the previous
    /// value.
    public func getAndUpdate(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        transact(sync: { Transition($0, try transform($0)) })
    }

    /// An effect that replaces the value with `transform` of it unless that is `nil`.
    public func updateSome(_ transform: @escaping @Sendable (Any) throws -> Any?) -> Effect {
        transact(sync: { Transition((), try transform($0)) })
    }

    /// An effect that replaces the value with `transform` of it unless that is `nil`, and
    /// succeeds with the previous value.
    public func getAndUpdateSome(_ transform: @escaping @Sendable (Any) throws -> Any?) -> Effect {
        transact(sync: { Transition($0, try transform($0)) })
    }

    /// An effect that replaces the value with `transform` of it unless that is `nil`, and
    /// succeeds with the value it holds afterwards.
    public func updateSomeAndGet(_ transform: @escaping @Sendable (Any) throws -> Any?) -> Effect {
        transact(sync: { value in
            let next = try transform(value)
            return Transition(next ?? value, next)
        })
    }

    /// An effect that applies `transform` to the value, stores the second element of the pair it
    /// returns and succeeds with the first.
    public func modify(_ transform: @escaping @Sendable (Any) throws -> (Any, Any)) -> Effect {
        transact(sync: { value in
            let (result, next) = try transform(value)
            return Transition(result, next)
        })
    }

    /// An effect that applies `transform` to the value and succeeds with the first element of
    /// the pair it returns, storing the second unless it is `nil`.
    public func modifySome(_ transform: @escaping @Sendable (Any) throws -> (Any, Any?)) -> Effect {
        transact(sync: { value in
            let (result, next) = try transform(value)
            return Transition(result, next)
        })
    }
}
