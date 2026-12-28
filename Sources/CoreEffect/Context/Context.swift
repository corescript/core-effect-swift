/// An immutable map of services and references, keyed by stable string IDs.
///
/// Every fiber runs with a context. A forked fiber starts with a snapshot of its parent's, and
/// providing a service or reference changes it only for the effect it is provided to. Updates
/// return a new context; the storage is copy-on-write, so a copy costs nothing until it changes.
public struct Context: Sendable {
    private var storage: [String: Box]

    /// Creates an empty context.
    public init() {
        storage = [:]
    }

    /// The context holding nothing.
    public static let empty = Context()

    /// Whether the context holds nothing.
    public var isEmpty: Bool { storage.isEmpty }

    /// The IDs of every value the context holds.
    public var ids: [String] { storage.keys.sorted() }

    /// The value stored under `id`, if any.
    public subscript(id: String) -> Any? { storage[id]?.value }

    /// Whether a value is stored under `id`.
    public func contains(_ id: String) -> Bool {
        storage[id] != nil
    }

    /// The value of `reference`: the one stored under its ID, or its default.
    public subscript(reference: Reference) -> Any {
        storage[reference.id]?.value ?? reference.defaultValue
    }

    /// Returns the context with `value` stored under `id`, replacing an earlier value.
    public func adding(_ id: String, _ value: Any) -> Context {
        var copy = self
        copy.storage[id] = Box(value)
        return copy
    }

    /// Returns the context with `value` stored for `reference`.
    public func adding(_ reference: Reference, _ value: Any) -> Context {
        adding(reference.id, value)
    }

    /// Returns the context without the value stored under `id`.
    public func removing(_ id: String) -> Context {
        guard storage[id] != nil else { return self }
        var copy = self
        copy.storage[id] = nil
        return copy
    }

    /// Returns the context with every value of `other` added, `other` winning on a shared ID.
    public func merging(_ other: Context) -> Context {
        guard !other.storage.isEmpty else { return self }
        guard !storage.isEmpty else { return other }
        var copy = self
        copy.storage.merge(other.storage) { _, new in new }
        return copy
    }
}
