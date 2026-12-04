// swift-format-ignore-file: AlwaysUseLowerCamelCase

import CoreEffect

extension Effect where Failure == Never, Requirements == NoRequirements {
    /// The effect of an `#effect` block or `@EffectFn` body; code that `EffectMacros` generates
    /// calls it.
    ///
    /// Each run calls `body` with a fresh scope and runs the effect it returns, so a block re-runs
    /// from its first statement every time the effect runs. With a non-nil `name`, the effect
    /// runs in a span of that name annotated with `fileID` and `line`.
    public static func __gen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body: @escaping @Sendable (__EffectGenScope<Success, Never, NoRequirements>) -> Effect
    ) -> Effect {
        Effect(
            raw: GenRuntime<Success>.block(name: name, fileID: fileID, line: line) {
                body(.init()).raw
            }
        )
    }

    /// The effect of a `#scoped` block, which opens a scope each time it runs.
    ///
    /// Each run runs the scoped effect `body` builds in the new scope, then closes the scope with
    /// the effect's exit.
    public static func __scopedGen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body:
            @escaping @Sendable (__ScopedEffectGenScope<Success, Never, NoRequirements>)
            -> ScopedEffect<Success, Never, NoRequirements>
    ) -> Effect {
        Effect.scoped(ScopedEffect.__gen(name: name, fileID: fileID, line: line, body))
    }
}

extension Effect {
    /// The effect of an `#effect` block or `@EffectFn` body for any failure and requirements;
    /// code that `EffectMacros` generates calls it.
    @_disfavoredOverload
    public static func __gen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body: @escaping @Sendable (__EffectGenScope<Success, Failure, Requirements>) -> Effect
    ) -> Effect {
        Effect(
            raw: GenRuntime<Success>.block(name: name, fileID: fileID, line: line) {
                body(.init()).raw
            }
        )
    }

    /// The effect of a `#scoped` block for any failure and requirements.
    @_disfavoredOverload
    public static func __scopedGen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body:
            @escaping @Sendable (__ScopedEffectGenScope<Success, Failure, Requirements>)
            -> ScopedEffect<Success, Failure, Requirements>
    ) -> Effect {
        Effect.scoped(ScopedEffect.__gen(name: name, fileID: fileID, line: line, body))
    }
}

/// The continuation scope of a lowered `#effect` block; code that `EffectMacros` generates uses
/// it.
///
/// It carries the block's three types, so every continuation is checked against them: a
/// `#yield` of an effect that fails with another error, or needs a service the block does not
/// list, does not compile.
public struct __EffectGenScope<Success, Failure: Error, Requirements>: Sendable {
    /// The effect type of the block's continuations.
    public typealias Continuation = Effect<Success, Failure, Requirements>

    /// Runs `effect`, then `next` with its value; `proof` is never called, and `{ $0 }`
    /// type-checks only when the block's requirements include the effect's.
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Failure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        Effect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an effect that cannot fail.
    @_disfavoredOverload
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        Effect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// The block succeeds with `value`.
    public func succeed(_ value: Success) -> Continuation {
        Effect(raw: .succeed(value))
    }

    /// The block fails with `error`: `throw` in a block.
    public func fail(_ error: Failure) -> Continuation {
        Effect(raw: .fail(error))
    }

    /// Returns `body`, giving the statements after an `if` or `switch` their type.
    public func join(
        _ body: @escaping @Sendable () -> Continuation
    ) -> @Sendable () -> Continuation {
        body
    }

    /// A `for` loop over a fresh iterator of `elements` each time it runs.
    ///
    /// It runs `body` per element: `.break` and running out of elements run `next()`, and
    /// `.return(value)` leaves the block.
    public func forEach<Elements: Sequence & Sendable>(
        _ elements: Elements,
        _ body:
            @escaping @Sendable (
                Elements.Element, __EffectGenScope<__LoopControl<Success>, Failure, Requirements>
            ) -> Effect<__LoopControl<Success>, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation where Elements.Element: Sendable {
        Effect(raw: GenRuntime<Success>.forEach(elements, { body($0, .init()).raw }) { next().raw })
    }

    /// A `while` loop, its conditions part of `body`: runs `body` until it ends with `.break`
    /// (then `next()`) or `.return(value)`.
    public func loop(
        _ body:
            @escaping @Sendable (__EffectGenScope<__LoopControl<Success>, Failure, Requirements>)
            -> Effect<__LoopControl<Success>, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        Effect(raw: GenRuntime<Success>.loop({ body(.init()).raw }) { next().raw })
    }

    /// A `repeat`-`while` loop: runs `body`, then `condition` after each iteration that
    /// continues, until it is `false` (then `next()`), `.break` or `.return(value)`.
    public func repeatWhile(
        _ body:
            @escaping @Sendable (__EffectGenScope<__LoopControl<Success>, Failure, Requirements>)
            -> Effect<__LoopControl<Success>, Failure, Requirements>,
        condition:
            @escaping @Sendable (__EffectGenScope<Bool, Failure, Requirements>)
            -> Effect<Bool, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        Effect(
            raw: GenRuntime<Success>.repeatWhile(
                { body(.init()).raw },
                condition: { condition(.init()).raw },
                then: { next().raw }
            )
        )
    }

    /// `do`/`catch`: a typed failure of the `body` region runs `handler`; the region or handler
    /// ends with `nil`, which runs `next()`, or a value, which leaves the block with it.
    public func `catch`(
        _ body:
            @escaping @Sendable (__EffectGenScope<Success?, any Error, Requirements>)
            -> Effect<Success?, any Error, Requirements>,
        handler:
            @escaping @Sendable (any Error, __EffectGenScope<Success?, Failure, Requirements>)
            -> Effect<Success?, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        Effect(
            raw: GenRuntime<Success>.catchRegion(
                body(.init()).raw,
                failing: (any Error).self,
                handler: { handler($0, .init()).raw },
                then: { next().raw }
            )
        )
    }

    /// `do throws(E)`/`catch`: as ``catch(_:handler:then:)``, the region failing with `E`.
    public func `catch`<RegionFailure: Error>(
        failing: RegionFailure.Type,
        _ body:
            @escaping @Sendable (__EffectGenScope<Success?, RegionFailure, Requirements>)
            -> Effect<Success?, RegionFailure, Requirements>,
        handler:
            @escaping @Sendable (
                RegionFailure, __EffectGenScope<Success?, Failure, Requirements>
            ) -> Effect<Success?, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        Effect(
            raw: GenRuntime<Success>.catchRegion(
                body(.init()).raw,
                failing: RegionFailure.self,
                handler: { handler($0, .init()).raw },
                then: { next().raw }
            )
        )
    }

    /// `defer`: runs the `body` region, then `finalizer` however the region ended,
    /// uninterruptibly; then `nil` runs `next()` and a value leaves the block with it.
    public func ensuring(
        _ body:
            @escaping @Sendable (__EffectGenScope<Success?, Failure, Requirements>)
            -> Effect<Success?, Failure, Requirements>,
        finalizer:
            @escaping @Sendable (__EffectGenScope<Void, Never, Requirements>)
            -> Effect<Void, Never, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        Effect(
            raw: GenRuntime<Success>.ensuringRegion(
                body(.init()).raw,
                finalizer: { finalizer(.init()).raw },
                then: { next().raw }
            )
        )
    }
}

extension __EffectGenScope where Failure == any Error {
    /// `bind` for an effect that cannot fail, in a block that fails with `any Error`.
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        Effect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an effect with any failure, widened to `any Error`.
    @_disfavoredOverload
    public func bind<Value, EffectFailure: Error, EffectRequirements>(
        _ effect: Effect<Value, EffectFailure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        Effect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }
}
