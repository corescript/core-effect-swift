/// The key of a service in the context: its ID, its type, and the requirement that proves an
/// effect has it.
///
/// `@Service` declares one for you: on a protocol `P`, an enum `PService` whose `Service` is
/// `any P` and whose `Requirement` is `any ProvidesP`; on a struct, the struct itself.
public protocol ServiceKey: Sendable {
    /// The type of the service.
    associatedtype Service: Sendable
    /// The requirement an effect that uses the service has, by convention `any Provides…`.
    associatedtype Requirement
    /// The stable ID the service is stored under.
    static var id: String { get }
}

/// The key of a reference: a context value with a default, such as the current concurrency.
///
/// An effect reads a reference with `#yield(Key.self)` or ``Effect/reference(_:)`` without
/// requiring it: a context that does not provide it yields ``defaultValue``.
public protocol ReferenceKey: Sendable {
    /// The type of the value.
    associatedtype Value: Sendable
    /// The stable ID the value is stored under.
    static var id: String { get }
    /// The value when no context provides one.
    static var defaultValue: Value { get }
}

/// Proof that the service `Tag` is in the context.
///
/// Every `Provides…` requirement protocol asks for one witness, and nothing outside this module
/// can create one (its only initializer is the synthesized, internal `init()`), so no type outside it can conform to a requirement protocol without a real
/// provision: an effect's `Requirements` can only be met by providing its services.
public struct ServiceWitness<Tag: ServiceKey>: Sendable {}

/// A service key as a value, for services whose key is only known at run time.
///
/// A tag made from an ID is trusted: the caller vouches that its `Requirement` names the service
/// stored under that ID.
public struct ServiceTag<Service: Sendable, Requirement>: Sendable {
    /// The stable ID the service is stored under.
    public let id: String

    /// A tag for the service stored under `id`.
    public init(_ id: String) {
        self.id = id
    }

    /// The tag of the service `key` names.
    public init<Key: ServiceKey>(_ key: Key.Type)
    where Key.Service == Service, Key.Requirement == Requirement {
        id = Key.id
    }

    /// An effect that reads the service and runs the effect `body` builds from it.
    public func use<Success, Failure: Error>(
        _ body: @escaping @Sendable (Service) -> Effect<Success, Failure, NoRequirements>
    ) -> Effect<Success, Failure, Requirement> {
        Effect(raw: Effect<Service, Never, Requirement>.service(self).rawFlatMap(body))
    }

    /// An effect that reads the service and succeeds with `body` of it.
    public func useSync<Success>(
        _ body: @escaping @Sendable (Service) -> Success
    ) -> Effect<Success, Never, Requirement> {
        Effect(raw: Effect<Service, Never, Requirement>.service(self).rawMap(body))
    }
}
