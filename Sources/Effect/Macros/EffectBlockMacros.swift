// The effect block macros. A block's closure is `async throws` only so the macro, not the type
// checker, reports `await` and `try` in a block with their rewrites; the closure never runs.
//
// A block that names only one of `failing:` and `requiring:` has an overload of its own, so it
// resolves without a contextual type: the channel it leaves out is `Never` or `NoRequirements`
// at the top level. Nested in another block, it is the enclosing block's instead, which
// `EffectMacros` gives the block when it lowers the enclosing one.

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

/// An effect written as sequential code that fails with `Failure` and needs no services; nested
/// in another block, it needs that block's services.
@freestanding(expression)
public macro effect<Success, Failure: Error>(
    _ name: String? = nil,
    failing: Failure.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// An effect written as sequential code that needs `Requirements` and cannot fail; nested in
/// another block, it fails as that block does.
@freestanding(expression)
public macro effect<Success, Requirements>(
    _ name: String? = nil,
    requiring: Requirements.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Never, Requirements> =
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

/// An effect written as sequential code that runs in a scope of its own, failing with `Failure`
/// and needing no services; nested in another block, it needs that block's services.
@freestanding(expression)
public macro scoped<Success, Failure: Error>(
    _ name: String? = nil,
    failing: Failure.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// An effect written as sequential code that runs in a scope of its own, needing
/// `Requirements` and unable to fail; nested in another block, it fails as that block does.
@freestanding(expression)
public macro scoped<Success, Requirements>(
    _ name: String? = nil,
    requiring: Requirements.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Never, Requirements> =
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

/// A scoped effect written as sequential code that fails with `Failure` and needs no services;
/// nested in another block, it needs that block's services.
@freestanding(expression)
public macro scopedEffect<Success, Failure: Error>(
    _ name: String? = nil,
    failing: Failure.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Failure, NoRequirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// A scoped effect written as sequential code that needs `Requirements` and cannot fail;
/// nested in another block, it fails as that block does.
@freestanding(expression)
public macro scopedEffect<Success, Requirements>(
    _ name: String? = nil,
    requiring: Requirements.Type,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Never, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// The `#effect` block `@EffectFn` makes of the body of an instance method that needs `self`
/// captured, such as a class's; every closure of the lowered block captures `[self]`, so the
/// body may use `self` implicitly as the method's body could.
@freestanding(expression)
public macro __effectFnBody<Success, Failure: Error, Requirements>(
    _ name: String? = nil,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")

/// The `#scopedEffect` block `@EffectFn` makes of the body of an instance method that needs
/// `self` captured; see `#__effectFnBody`.
@freestanding(expression)
public macro __scopedEffectFnBody<Success, Failure: Error, Requirements>(
    _ name: String? = nil,
    fileID: StaticString = #fileID,
    line: UInt = #line,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Failure, Requirements> =
    #externalMacro(module: "EffectMacros", type: "EffectGenMacro")
