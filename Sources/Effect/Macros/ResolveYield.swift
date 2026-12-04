// swift-format-ignore-file: AlwaysUseLowerCamelCase
// What `#yield(x)` yields, as an effect for a block's `bind`. Code that `EffectMacros` generates
// calls these; they are free functions so `@Service` can add an overload for a protocol's
// metatype in any module.

/// An unscoped effect value, such as an ``Effect`` or a custom ``Effectful``, as an ``Effect``.
public func __resolveYield<Body: Effectful>(_ effect: Body)
    -> Effect<Body.Success, Body.Failure, Body.Requirements> where Body.ScopeKind == Unscoped
{
    Effect(raw: effect.eraseToCoreEffect())
}

/// A scoped effect value as a ``ScopedEffect``, which only a scoped block's `bind` accepts.
public func __resolveYield<Body: Effectful>(_ effect: Body)
    -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements> where Body.ScopeKind == Scoped
{
    ScopedEffect(raw: effect.eraseToCoreEffect())
}

/// An exit, as the effect that ends as it did.
public func __resolveYield<Success, Failure: Error>(_ exit: Exit<Success, Failure>)
    -> Effect<Success, Failure, NoRequirements>
{
    Effect(exit: exit)
}

/// The service a ``ServiceKey`` names: a struct service, or the `…Service` key of a protocol
/// service.
public func __resolveYield<Key: ServiceKey>(_ key: Key.Type)
    -> Effect<Key.Service, Never, Key.Requirement>
{
    Effect.service(key)
}

/// The service a ``ServiceTag`` names.
public func __resolveYield<Service: Sendable, Requirement>(
    _ tag: ServiceTag<Service, Requirement>
) -> Effect<Service, Never, Requirement> {
    Effect.service(tag)
}

/// The value of the reference a ``ReferenceKey`` names: the one provided, or its default.
public func __resolveYield<Reference: ReferenceKey>(_ reference: Reference.Type)
    -> Effect<Reference.Value, Never, NoRequirements>
{
    Effect.reference(reference)
}

// What a `#yield` expands to when Swift type-checks a block's statements before the block is
// lowered, as it does for `defer` bodies. The lowering replaces every call, so none ever runs.

/// Stands in for `#yield` of an effect before lowering; never called.
public func __yieldPlaceholder<Body: Effectful>(_ effect: Body) -> Body.Success {
    unlowered()
}

/// Stands in for `#yield` of an exit before lowering; never called.
public func __yieldPlaceholder<Success, Failure: Error>(_ exit: Exit<Success, Failure>) -> Success {
    unlowered()
}

/// Stands in for `#yield` of a service key before lowering; never called.
public func __yieldPlaceholder<Key: ServiceKey>(_ key: Key.Type) -> Key.Service {
    unlowered()
}

/// Stands in for `#yield` of a service tag before lowering; never called.
public func __yieldPlaceholder<Service: Sendable, Requirement>(
    _ tag: ServiceTag<Service, Requirement>
) -> Service {
    unlowered()
}

/// Stands in for `#yield` of a reference key before lowering; never called.
public func __yieldPlaceholder<Reference: ReferenceKey>(_ reference: Reference.Type)
    -> Reference.Value
{
    unlowered()
}

/// Stands in for `#yield` of a `@Service` protocol before lowering; never called.
public func __yieldPlaceholder<Service>(_ service: Service.Type) -> Service {
    unlowered()
}

private func unlowered() -> Never {
    preconditionFailure("#yield ran outside the effect block that should have lowered it.")
}
