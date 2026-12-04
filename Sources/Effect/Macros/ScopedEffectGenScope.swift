// swift-format-ignore-file: AlwaysUseLowerCamelCase

import CoreEffect

extension ScopedEffect where Failure == Never, Requirements == NoRequirements {
    /// The scoped effect of a `#scopedEffect` block or a scoped `@EffectFn` body; code that
    /// `EffectMacros` generates calls it.
    ///
    /// Each run calls `body` with a fresh scope and runs the scoped effect it returns in the
    /// caller's scope; `name`, `fileID` and `line` are as for ``Effect/__gen(name:fileID:line:_:)``.
    public static func __gen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body:
            @escaping @Sendable (__ScopedEffectGenScope<Success, Never, NoRequirements>)
            -> ScopedEffect
    ) -> ScopedEffect {
        ScopedEffect(
            raw: GenRuntime<Success>.block(name: name, fileID: fileID, line: line) {
                body(.init()).raw
            }
        )
    }
}

extension ScopedEffect {
    /// The scoped effect of a `#scopedEffect` block for any failure and requirements.
    @_disfavoredOverload
    public static func __gen(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body:
            @escaping @Sendable (__ScopedEffectGenScope<Success, Failure, Requirements>)
            -> ScopedEffect
    ) -> ScopedEffect {
        ScopedEffect(
            raw: GenRuntime<Success>.block(name: name, fileID: fileID, line: line) {
                body(.init()).raw
            }
        )
    }
}

/// The continuation scope of a lowered `#scoped` or `#scopedEffect` block; code that
/// `EffectMacros` generates uses it.
///
/// It has every member of ``__EffectGenScope``, with ``ScopedEffect`` continuations, and binds
/// scoped effects as well as unscoped ones: its continuations run in the scope the block runs
/// in, so a scoped effect bound in it adds its finalizers there.
public struct __ScopedEffectGenScope<Success, Failure: Error, Requirements>: Sendable {
    /// The effect type of the block's continuations.
    public typealias Continuation = ScopedEffect<Success, Failure, Requirements>

    /// Runs `effect`, then `next` with its value; `proof` is never called, and `{ $0 }`
    /// type-checks only when the block's requirements include the effect's.
    public func bind<Value, EffectRequirements>(
        _ effect: ScopedEffect<Value, Failure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for a scoped effect that cannot fail.
    @_disfavoredOverload
    public func bind<Value, EffectRequirements>(
        _ effect: ScopedEffect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an unscoped effect.
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Failure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an unscoped effect that cannot fail.
    @_disfavoredOverload
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// The block succeeds with `value`.
    public func succeed(_ value: Success) -> Continuation {
        ScopedEffect(raw: .succeed(value))
    }

    /// The block fails with `error`: `throw` in a block.
    public func fail(_ error: Failure) -> Continuation {
        ScopedEffect(raw: .fail(error))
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
                Elements.Element,
                __ScopedEffectGenScope<__LoopControl<Success>, Failure, Requirements>
            ) -> ScopedEffect<__LoopControl<Success>, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation where Elements.Element: Sendable {
        ScopedEffect(
            raw: GenRuntime<Success>.forEach(elements, { body($0, .init()).raw }) { next().raw }
        )
    }

    /// A `while` loop, its conditions part of `body`: runs `body` until it ends with `.break`
    /// (then `next()`) or `.return(value)`.
    public func loop(
        _ body:
            @escaping @Sendable (
                __ScopedEffectGenScope<__LoopControl<Success>, Failure, Requirements>
            )
            -> ScopedEffect<__LoopControl<Success>, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.loop({ body(.init()).raw }) { next().raw })
    }

    /// A `repeat`-`while` loop: runs `body`, then `condition` after each iteration that
    /// continues, until it is `false` (then `next()`), `.break` or `.return(value)`.
    public func repeatWhile(
        _ body:
            @escaping @Sendable (
                __ScopedEffectGenScope<__LoopControl<Success>, Failure, Requirements>
            )
            -> ScopedEffect<__LoopControl<Success>, Failure, Requirements>,
        condition:
            @escaping @Sendable (__ScopedEffectGenScope<Bool, Failure, Requirements>)
            -> ScopedEffect<Bool, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        ScopedEffect(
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
            @escaping @Sendable (__ScopedEffectGenScope<Success?, any Error, Requirements>)
            -> ScopedEffect<Success?, any Error, Requirements>,
        handler:
            @escaping @Sendable (any Error, __ScopedEffectGenScope<Success?, Failure, Requirements>)
            -> ScopedEffect<Success?, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        ScopedEffect(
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
            @escaping @Sendable (__ScopedEffectGenScope<Success?, RegionFailure, Requirements>)
            -> ScopedEffect<Success?, RegionFailure, Requirements>,
        handler:
            @escaping @Sendable (
                RegionFailure, __ScopedEffectGenScope<Success?, Failure, Requirements>
            ) -> ScopedEffect<Success?, Failure, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        ScopedEffect(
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
            @escaping @Sendable (__ScopedEffectGenScope<Success?, Failure, Requirements>)
            -> ScopedEffect<Success?, Failure, Requirements>,
        finalizer:
            @escaping @Sendable (__ScopedEffectGenScope<Void, Never, Requirements>)
            -> ScopedEffect<Void, Never, Requirements>,
        then next: @escaping @Sendable () -> Continuation
    ) -> Continuation {
        ScopedEffect(
            raw: GenRuntime<Success>.ensuringRegion(
                body(.init()).raw,
                finalizer: { finalizer(.init()).raw },
                then: { next().raw }
            )
        )
    }
}

extension __ScopedEffectGenScope where Failure == any Error {
    /// `bind` for a scoped effect that cannot fail, in a block that fails with `any Error`.
    public func bind<Value, EffectRequirements>(
        _ effect: ScopedEffect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for a scoped effect with any failure, widened to `any Error`.
    @_disfavoredOverload
    public func bind<Value, EffectFailure: Error, EffectRequirements>(
        _ effect: ScopedEffect<Value, EffectFailure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an unscoped effect that cannot fail, in a block that fails with `any Error`.
    public func bind<Value, EffectRequirements>(
        _ effect: Effect<Value, Never, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }

    /// `bind` for an unscoped effect with any failure, widened to `any Error`.
    @_disfavoredOverload
    public func bind<Value, EffectFailure: Error, EffectRequirements>(
        _ effect: Effect<Value, EffectFailure, EffectRequirements>,
        _ proof: (Requirements) -> EffectRequirements,
        _ next: @escaping @Sendable (Value) -> Continuation
    ) -> Continuation {
        ScopedEffect(raw: GenRuntime<Success>.bind(effect.raw) { next($0).raw })
    }
}
