import Synchronization

/// A context key with a default value, for ambient settings such as the scheduler.
///
/// Reading a reference that no context provides yields its default, which is computed the first
/// time anything reads it and then kept for the life of the reference.
public final class Reference: Sendable {
    /// The stable ID the reference is stored under.
    public let id: String
    private let makeDefault: @Sendable () -> Any
    private let cachedDefault = Mutex<Box?>(nil)

    /// Creates a reference stored under `id` whose default `makeDefault` computes once.
    public init(_ id: String, defaultValue makeDefault: @escaping @Sendable () -> Any) {
        self.id = id
        self.makeDefault = makeDefault
    }

    /// The default value, computed on first use.
    public var defaultValue: Any {
        cachedDefault.withLock { cached in
            if let cached { return cached.value }
            let value = Box(makeDefault())
            cached = value
            return value.value
        }
    }
}
