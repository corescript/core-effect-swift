import CoreEffect
import Synchronization

/// A service or reference key whose typed values are stored as values of an erased type, such
/// as the current scope (a `CoreEffect.Scope`) or the current concurrency.
///
/// Typed code reads and writes such keys through ``erasedValue(_:for:)`` and
/// ``projectedValue(_:for:as:)``; keys without this conformance store their values as they are.
protocol ErasedValueBridging {
    /// The erased value the runtime stores for the typed `value`.
    static func erase(_ value: Any) -> Any
    /// The typed value for the erased `value`, or `nil` when it stands for none.
    static func project(_ value: Any) -> Any?
}

/// The value to store in the erased context for `value` under `key`.
func erasedValue<Key>(_ value: Any, for key: Key.Type) -> Any {
    guard let bridging = key as? any ErasedValueBridging.Type else { return value }
    return bridging.erase(value)
}

/// The typed value of the erased `value` stored under `key`, or the defect naming both types.
func projectedValue<Key, Value>(_ value: Any, for key: Key.Type, as type: Value.Type)
    throws(TypeMismatchDefect) -> Value
{
    guard let bridging = key as? any ErasedValueBridging.Type,
        let projected = bridging.project(value)
    else { return try unbox(value, as: Value.self) }
    return try unbox(projected, as: Value.self)
}

/// A reference key that names a reference the runtime itself defines, such as
/// `CoreEffect.References.currentConcurrency`, so its default is the runtime's.
protocol RuntimeReferenceKey: ReferenceKey {
    /// The runtime's reference.
    static var reference: CoreEffect.Reference { get }
}

/// The erased reference each typed reference key reads, made once per key type.
enum ReferenceRegistry {
    private static let references = Mutex<[ObjectIdentifier: CoreEffect.Reference]>([:])

    static func reference<Key: ReferenceKey>(for key: Key.Type) -> CoreEffect.Reference {
        if let runtime = key as? any RuntimeReferenceKey.Type { return runtime.reference }
        return references.withLock { references in
            if let reference = references[ObjectIdentifier(key)] { return reference }
            let reference = CoreEffect.Reference(Key.id) { Key.defaultValue }
            references[ObjectIdentifier(key)] = reference
            return reference
        }
    }
}
