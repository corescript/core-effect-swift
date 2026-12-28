// swift-format-ignore-file: AlwaysUseLowerCamelCase
// A block nested in another block's body is lowered by the outer block: Swift rejects a macro
// whose expansion uses the same macro. The nested block then has no macro declaration to type
// it, so `__nestedBlock` does: `success` is the block's body as written, with each `#yield` a
// `__yieldPlaceholder` and each block nested in it a `__blockPlaceholder`, which Swift infers
// the block's success type from as it does for the macro; the lowered block alone cannot give
// it, because its continuations are type-checked one at a time. `success` never runs.

/// A nested effect block, typed by its body as written and the failure and requirements it
/// names or takes from the enclosing block; never calls `success`.
public func __nestedBlock<Success, Failure: Error, Requirements>(
    success: () async throws -> Success,
    failing: Failure.Type,
    requiring: Requirements.Type,
    _ block: Effect<Success, Failure, Requirements>
) -> Effect<Success, Failure, Requirements> {
    block
}

/// A nested scoped effect block, typed as `__nestedBlock` types an effect block.
public func __nestedBlock<Success, Failure: Error, Requirements>(
    success: () async throws -> Success,
    failing: Failure.Type,
    requiring: Requirements.Type,
    _ block: ScopedEffect<Success, Failure, Requirements>
) -> ScopedEffect<Success, Failure, Requirements> {
    block
}

// What a block nested in a nested block's `success` closure becomes: functions with the
// signatures of the macro declarations, so the closure type-checks as the body did before the
// outer block was lowered. None of them runs.

/// Stands in for `#effect { … }` or `#scoped { … }` in a nested block's `success`; never runs.
public func __blockPlaceholder<Success>(
    _ body: () async throws -> Success
) -> Effect<Success, Never, NoRequirements> {
    unlowered()
}

/// Stands in for `#effect(failing:requiring:) { … }` or `#scoped(failing:requiring:) { … }`
/// in a nested block's `success`; never runs.
public func __blockPlaceholder<Success, Failure: Error, Requirements>(
    failing: Failure.Type = Failure.self,
    requiring: Requirements.Type = Requirements.self,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, Requirements> {
    unlowered()
}

/// Stands in for `#effect(failing:) { … }` or `#scoped(failing:) { … }` in a nested block's
/// `success`; never runs.
public func __blockPlaceholder<Success, Failure: Error>(
    failing: Failure.Type,
    _ body: () async throws -> Success
) -> Effect<Success, Failure, NoRequirements> {
    unlowered()
}

/// Stands in for `#effect(requiring:) { … }` or `#scoped(requiring:) { … }` in a nested
/// block's `success`; never runs.
public func __blockPlaceholder<Success, Requirements>(
    requiring: Requirements.Type,
    _ body: () async throws -> Success
) -> Effect<Success, Never, Requirements> {
    unlowered()
}

/// Stands in for `#scopedEffect { … }` in a nested block's `success`; never runs.
public func __scopedBlockPlaceholder<Success>(
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Never, NoRequirements> {
    unlowered()
}

/// Stands in for `#scopedEffect(failing:requiring:) { … }` in a nested block's `success`; never
/// runs.
public func __scopedBlockPlaceholder<Success, Failure: Error, Requirements>(
    failing: Failure.Type = Failure.self,
    requiring: Requirements.Type = Requirements.self,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Failure, Requirements> {
    unlowered()
}

/// Stands in for `#scopedEffect(failing:) { … }` in a nested block's `success`; never runs.
public func __scopedBlockPlaceholder<Success, Failure: Error>(
    failing: Failure.Type,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Failure, NoRequirements> {
    unlowered()
}

/// Stands in for `#scopedEffect(requiring:) { … }` in a nested block's `success`; never runs.
public func __scopedBlockPlaceholder<Success, Requirements>(
    requiring: Requirements.Type,
    _ body: () async throws -> Success
) -> ScopedEffect<Success, Never, Requirements> {
    unlowered()
}
