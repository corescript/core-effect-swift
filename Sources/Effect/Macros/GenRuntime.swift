import CoreEffect
import Synchronization

/// The erased runtime of a lowered effect block, shared by the unscoped and scoped continuation
/// scopes, which differ only in the types they wrap it in.
///
/// Every loop runs on the engine's trampoline: an iteration's continuation returns the next
/// iteration's effect instead of calling it, so the stack stays flat however many iterations
/// run. `Success` is the block's success type, which loops and regions read their results as.
enum GenRuntime<Success> {
    /// Runs the effect `body` builds anew each time the block runs, in a span named `name` when
    /// there is one.
    static func block(
        name: String?,
        fileID: StaticString,
        line: UInt,
        _ body: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        spanned(.suspend(body), name: name, fileID: fileID, line: line)
    }

    /// `effect.flatMap(next)`, with the value asserted as `Value`.
    static func bind<Value>(
        _ effect: RawEffect,
        _ next: @escaping @Sendable (Value) -> RawEffect
    ) -> RawEffect {
        effect.flatMap { value in next(try unbox(value, as: Value.self)) }
    }

    /// Runs `step` until it succeeds with `.break` (then `next()`) or `.return(value)`.
    static func loop(
        _ step: @escaping @Sendable () -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        .suspend { iterate(step, then: next) }
    }

    /// A `for` loop over a fresh iterator of `elements` each time it runs.
    static func forEach<Elements: Sequence & Sendable>(
        _ elements: Elements,
        _ body: @escaping @Sendable (Elements.Element) -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect where Elements.Element: Sendable {
        .suspend {
            let iterator = IteratorBox(elements.makeIterator())
            return iterate(
                {
                    guard let element = iterator.next() else {
                        return .succeed(__LoopControl<Success>.break)
                    }
                    return body(element)
                },
                then: next
            )
        }
    }

    /// A `repeat`-`while` loop: `condition` runs after each iteration that continues.
    static func repeatWhile(
        _ body: @escaping @Sendable () -> RawEffect,
        condition: @escaping @Sendable () -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        loop(
            {
                body().flatMap { control in
                    guard case .continue = try unbox(control, as: __LoopControl<Success>.self)
                    else {
                        return .succeed(control)
                    }
                    return condition().map { again in
                        try unbox(again, as: Bool.self)
                            ? __LoopControl<Success>.continue : __LoopControl<Success>.break
                    }
                }
            },
            then: next
        )
    }

    /// A `do`/`catch` region: a typed failure of `body` runs `handler` with it as an `Error`.
    static func catchRegion<RegionFailure: Error>(
        _ body: RawEffect,
        failing: RegionFailure.Type,
        handler: @escaping @Sendable (RegionFailure) -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        region(
            body.catch { error in handler(try unboxFailure(error, as: RegionFailure.self)) },
            then: next
        )
    }

    /// A `defer` region: `finalizer` runs after `body`, however it ends, uninterruptibly.
    static func ensuringRegion(
        _ body: RawEffect,
        finalizer: @escaping @Sendable () -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        region(body.onExit { _ in finalizer() }, then: next)
    }

    /// Ends a region that succeeds with `Success?`: `nil` runs `next()`, a value leaves the
    /// block with it.
    static func region(_ body: RawEffect, then next: @escaping @Sendable () -> RawEffect)
        -> RawEffect
    {
        body.flatMap { value in
            guard let result = try unbox(value, as: Success?.self) else { return next() }
            return .succeed(result)
        }
    }

    private static func iterate(
        _ step: @escaping @Sendable () -> RawEffect,
        then next: @escaping @Sendable () -> RawEffect
    ) -> RawEffect {
        step().flatMap { control in
            switch try unbox(control, as: __LoopControl<Success>.self) {
            case .continue: iterate(step, then: next)
            case .break: next()
            case .return(let value): .succeed(value)
            }
        }
    }
}

/// Runs `effect` in a span named `name`, annotated with the source location, when there is a
/// name; Effect's `fn` and `withSpan`.
func spanned(_ effect: RawEffect, name: String?, fileID: StaticString, line: UInt) -> RawEffect {
    guard let name else { return effect }
    return effect.withSpan(name, fileID: String(describing: fileID), line: Int(line))
}

/// An iterator that one run of a loop pulls from; the run's fiber is its only user.
private final class IteratorBox<Base: IteratorProtocol>: Sendable where Base.Element: Sendable {
    private let base: Mutex<Base>

    init(_ base: sending Base) {
        self.base = Mutex(base)
    }

    func next() -> Base.Element? {
        base.withLock { $0.next() }
    }
}
