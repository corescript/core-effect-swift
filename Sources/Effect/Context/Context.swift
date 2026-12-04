import CoreEffect

/// An immutable map of services and references whose type proves which services it holds.
///
/// `Services` is a requirement composition such as `any ProvidesCartStore & ProvidesLogger`: a
/// `Context<Services>` holds every service those requirements name, which is what lets
/// ``Effectful/providingContext(_:)`` satisfy an effect needing `Services`.
public struct Context<Services>: Sendable {
    let raw: RawContext

    /// A context holding only `service`, under `key`.
    public static func make<Key: ServiceKey>(_ key: Key.Type, _ service: Key.Service) -> Context
    where Services == Key.Requirement {
        Context(raw: RawContext().adding(Key.id, erasedValue(service, for: key)))
    }

    /// The service `key` names, which the context's type proves it holds.
    public func service<Key: ServiceKey>(for key: Key.Type) -> Key.Service
    where Services == Key.Requirement {
        service(for: key) { $0 }
    }

    /// The service `key` names, which the context's type proves it holds.
    ///
    /// `proof` is never called: `{ $0 }` type-checks exactly when `Services` includes the
    /// service's requirement.
    public func service<Key: ServiceKey>(
        for key: Key.Type,
        _ proof: (Services) -> Key.Requirement
    ) -> Key.Service {
        guard let service = optionalService(for: key) else {
            preconditionFailure("A Context<\(Services.self)> does not hold \(Key.id).")
        }
        return service
    }

    /// The service `key` names, or `nil` when the context does not hold it.
    public func optionalService<Key: ServiceKey>(for key: Key.Type) -> Key.Service? {
        guard let value = raw[Key.id] else { return nil }
        return try? projectedValue(value, for: key, as: Key.Service.self)
    }

    /// The value of the reference `key` names: the one the context holds, or its default.
    public func reference<Key: ReferenceKey>(for key: Key.Type) -> Key.Value {
        let value = raw[ReferenceRegistry.reference(for: key)]
        return (try? projectedValue(value, for: key, as: Key.Value.self)) ?? Key.defaultValue
    }

    /// Returns the context with the reference `key` set to `value`.
    public func addingReference<Key: ReferenceKey>(_ key: Key.Type, _ value: Key.Value) -> Context {
        Context(raw: raw.adding(Key.id, erasedValue(value, for: key)))
    }

    /// Returns the context without the service `key` names; it then proves no services.
    public func removing<Key: ServiceKey>(_ key: Key.Type) -> Context<NoRequirements> {
        Context<NoRequirements>(raw: raw.removing(Key.id))
    }
}

extension Context where Services == NoRequirements {
    /// The context holding nothing.
    public static var empty: Context { Context(raw: RawContext()) }
}
