// The macros `EffectMacros` implements. A macro cannot be `@_disfavoredOverload`; the overloads
// resolve without it. A block's closure is `async throws` only so the macro, not the type
// checker, reports `await` and `try` in a block with their rewrites; the closure never runs.

/// The value of an effect inside an effect block: the block runs `effect` and continues with its
/// value, or fails as it fails.
@freestanding(expression)
public macro yield<E: Effectful>(_ effect: E) -> E.Success =
    #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// The value of an exit inside an effect block, or the block's failure for a failed exit.
@freestanding(expression)
public macro yield<Success, Failure: Error>(_ exit: Exit<Success, Failure>) -> Success =
    #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// The service a key names, inside an effect block that requires it.
@freestanding(expression)
public macro yield<Key: ServiceKey>(_ key: Key.Type) -> Key.Service =
    #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// The service a tag names, inside an effect block that requires it.
@freestanding(expression)
public macro yield<Service: Sendable, Requirement>(
    _ tag: ServiceTag<Service, Requirement>
) -> Service = #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// The value of a reference inside an effect block: the one provided, or its default.
@freestanding(expression)
public macro yield<Reference: ReferenceKey>(_ reference: Reference.Type) -> Reference.Value =
    #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// The service a `@Service` protocol names, inside an effect block that requires it.
@freestanding(expression)
public macro yield<Service>(_ service: Service.Type) -> Service =
    #externalMacro(module: "EffectMacros", type: "YieldMacro")

/// An effect written as sequential code that cannot fail and needs no services; `#yield` runs
/// an effect and continues with its value.
@freestanding(expression)
public macro effect<Success>(
    _ name: String? = nil,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Never, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// An effect written as sequential code, failing with `Failure` and needing `Requirements`,
/// which the context or the `failing:` and `requiring:` arguments give.
@freestanding(expression)
public macro effect<Success, Failure: Error, Requirements>(
    _ name: String? = nil,
    failing: Failure.Type = Failure.self,
    requiring: Requirements.Type = Requirements.self,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// An effect written as sequential code that runs in a scope of its own: scoped effects it
/// yields add their finalizers to that scope, which closes when the block ends.
@freestanding(expression)
public macro scoped<Success>(
    _ name: String? = nil,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Never, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// An effect written as sequential code that runs in a scope of its own, failing with `Failure`
/// and needing `Requirements`.
@freestanding(expression)
public macro scoped<Success, Failure: Error, Requirements>(
    _ name: String? = nil,
    failing: Failure.Type = Failure.self,
    requiring: Requirements.Type = Requirements.self,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// A scoped effect written as sequential code: scoped effects it yields add their finalizers to
/// the scope it runs in.
@freestanding(expression)
public macro scopedEffect<Success>(
    _ name: String? = nil,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Never, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// A scoped effect written as sequential code, failing with `Failure` and needing
/// `Requirements`.
@freestanding(expression)
public macro scopedEffect<Success, Failure: Error, Requirements>(
    _ name: String? = nil,
    failing: Failure.Type = Failure.self,
    requiring: Requirements.Type = Requirements.self,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Failure, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// Writes a function returning an `Effect` or `ScopedEffect` as an effect block that runs in a
/// span named `name`, by default `Module::Type.function`.
@attached(body)
public macro EffectFn(_ name: String? = nil) =
    #externalMacro(module: "EffectMacros", type: "EffectFnMacro")

/// `@EffectFn(span: .none)`: the same authoring as `@EffectFn`, with no span
/// (`Effect.fnUntraced`).
///
/// The function's body becomes an unnamed effect block, so a failure it ends with carries no
/// span or source location of the function.
@attached(body)
public macro EffectFn(span: EffectFnSpan) =
    #externalMacro(module: "EffectMacros", type: "EffectFnMacro")

/// Span options for `@EffectFn`.
public enum EffectFnSpan: Sendable {
    /// The function's effect runs in no span.
    case none
}

/// Declares a service: on a protocol `P`, its requirement protocol `ProvidesP`, its key
/// `PService` and its `#yield` resolver; on a struct, the struct is its own key. Both get
/// `asLayer()` and `layer(_:)`. The ID defaults to `Module::Name`.
@attached(peer, names: prefixed(Provides), suffixed(Service), named(__resolveYield))
@attached(
    extension,
    conformances: ServiceKey,
    names: named(Service),
    named(Requirement),
    named(id),
    named(asLayer),
    named(layer)
)
public macro Service(_ id: String? = nil) =
    #externalMacro(module: "EffectMacros", type: "ServiceMacro")

/// Makes a struct that conforms to `Provides…` protocols a named layer output: it gets the
/// witnesses and a `make(_:…)` that merges one layer per service.
// `arbitrary`: `prefixed(_witness_)` would cover only `_witness_<StructName>`.
@attached(member, names: arbitrary)
public macro Layer() = #externalMacro(module: "EffectMacros", type: "LayerMacro")

/// Merges layers into one that provides every service `merged` lists, checking that each comes
/// from one of the layers.
@freestanding(expression)
public macro mergeLayers<Merged, each Out, Failure: Error, In>(
    as merged: Merged.Type,
    _ layers: repeat Layer<each Out, Failure, In>
) -> Layer<Merged, Failure, In> =
    #externalMacro(module: "EffectMacros", type: "MergeLayersMacro")

/// Provides `value` as the service `service` names to `effect`, which needs nothing else.
@freestanding(expression)
public macro provideService<Service, Success, Failure: Error, Requirements>(
    _ service: Service.Type,
    _ value: Service,
    to effect: Effect<Success, Failure, Requirements>
) -> Effect<Success, Failure, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "ProvideServiceMacro")

/// Provides `value` as the service `service` names to `effect`, leaving the requirements
/// `remaining`.
@freestanding(expression)
public macro provideService<Service, Success, Failure: Error, Requirements, Remaining>(
    _ service: Service.Type,
    _ value: Service,
    to effect: Effect<Success, Failure, Requirements>,
    remaining: Remaining.Type
) -> Effect<Success, Failure, Remaining> =
    #externalMacro(module: "EffectMacros", type: "ProvideServiceMacro")

/// Provides `layer` to `effect`, whose requirements its output covers.
@freestanding(expression)
public macro provide<Out, LayerFailure: Error, In, Success, Failure: Error, Requirements>(
    _ layer: Layer<Out, LayerFailure, In>,
    to effect: Effect<Success, Failure, Requirements>
) -> Effect<Success, Failure, In> =
    #externalMacro(module: "EffectMacros", type: "ProvideMacro")

/// Provides `layer`, which provides the services `provided` lists, to `effect`, which needs
/// nothing else.
@freestanding(expression)
public macro provide<Out, LayerFailure: Error, In, Provided, Success, Failure: Error, Requirements>(
    _ layer: Layer<Out, LayerFailure, In>,
    as provided: Provided.Type,
    to effect: Effect<Success, Failure, Requirements>
) -> Effect<Success, Failure, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "ProvideMacro")

/// Provides `layer`, which provides the services `provided` lists, to `effect`, leaving the
/// requirements `remaining`.
@freestanding(expression)
public macro provide<
    Out,
    LayerFailure: Error,
    In,
    Provided,
    Success,
    Failure: Error,
    Requirements,
    Remaining
>(
    _ layer: Layer<Out, LayerFailure, In>,
    as provided: Provided.Type,
    to effect: Effect<Success, Failure, Requirements>,
    remaining: Remaining.Type
) -> Effect<Success, Failure, Remaining> =
    #externalMacro(module: "EffectMacros", type: "ProvideMacro")

/// Accepted only so the macro can report that a partial provision needs `as:`.
@freestanding(expression)
public macro provide<
    Out,
    LayerFailure: Error,
    In,
    Success,
    Failure: Error,
    Requirements,
    Remaining
>(
    _ layer: Layer<Out, LayerFailure, In>,
    to effect: Effect<Success, Failure, Requirements>,
    remaining: Remaining.Type
) -> Effect<Success, Failure, Remaining> =
    #externalMacro(module: "EffectMacros", type: "ProvideMacro")
