import Synchronization

/// A mutable cell that fibers read and update atomically.
///
/// Each update runs its transform while holding the cell's lock, so concurrent updates never
/// interleave; a transform must therefore not touch the same cell.
public final class Ref: Sendable {
    private let cell: Mutex<Box>

    /// Creates a cell holding `initialValue`.
    public init(_ initialValue: Any) {
        cell = Mutex(Box(initialValue))
    }

    /// An effect that creates a cell holding `initialValue`.
    public static func make(_ initialValue: Any) -> Effect {
        let initialValue = Box(initialValue)
        return .sync { Ref(initialValue.value) }
    }

    /// The current value, read at once.
    public func getSync() -> Any {
        cell.withLock { $0.value }
    }

    /// Replaces the value at once.
    public func setSync(_ value: Any) {
        let value = Box(value)
        cell.withLock { $0 = value }
    }

    /// An effect that succeeds with the current value.
    public var get: Effect {
        .sync { self.getSync() }
    }

    /// An effect that replaces the value.
    public func set(_ value: Any) -> Effect {
        let value = Box(value)
        return .sync { self.setSync(value.value) }
    }

    /// An effect that replaces the value and succeeds with the previous one.
    public func getAndSet(_ value: Any) -> Effect {
        let value = Box(value)
        return modify { previous in (previous, value.value) }
    }

    /// An effect that replaces the value with `transform` of it.
    public func update(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        modify { previous in ((), try transform(previous)) }
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the new value.
    public func updateAndGet(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        modify { previous in
            let next = try transform(previous)
            return (next, next)
        }
    }

    /// An effect that replaces the value with `transform` of it and succeeds with the previous
    /// value.
    public func getAndUpdate(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        modify { previous in (previous, try transform(previous)) }
    }

    /// An effect that applies `transform` to the value, stores the second element of the pair it
    /// returns and succeeds with the first.
    public func modify(_ transform: @escaping @Sendable (Any) throws -> (Any, Any)) -> Effect {
        .sync {
            try self.cell.withLock { cell in
                let (result, next) = try transform(cell.value)
                cell = Box(next)
                return Box(result)
            }
            .value
        }
    }

    /// An effect that replaces the value with `transform` of it when that is not `nil`.
    public func updateSome(_ transform: @escaping @Sendable (Any) throws -> Any?) -> Effect {
        modify { previous in ((), try transform(previous) ?? previous) }
    }

    /// An effect that applies `transform` to the value and succeeds with the first element of the
    /// pair it returns, storing the second element unless it is `nil`.
    public func modifySome(_ transform: @escaping @Sendable (Any) throws -> (Any, Any?)) -> Effect {
        modify { previous in
            let (result, next) = try transform(previous)
            return (result, next ?? previous)
        }
    }
}
