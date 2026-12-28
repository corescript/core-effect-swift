import CoreEffect

/// At most one fiber managed inside a scope, as Effect's `FiberHandle`.
///
/// Setting the handle interrupts the fiber it held, unless the set asks for `onlyIfMissing`. A
/// fiber leaves the handle when it ends, and closing the scope the handle was made in interrupts
/// every fiber the handle still owns, replaced fibers that are still being interrupted included.
/// The first typed failure of a held fiber fails ``join``.
public final class FiberHandle<Success: Sendable, Failure: Error>: Sendable {
    let raw: CoreEffect.FiberHandle

    init(raw: CoreEffect.FiberHandle) {
        self.raw = raw
    }

    /// A scoped effect that creates an empty handle and succeeds with it.
    ///
    /// Closing the scope closes the handle: it interrupts every fiber the handle owns, waits for
    /// them, and ends ``join``. A closed handle holds nothing.
    public static func make() -> ScopedEffect<FiberHandle, Never, NoRequirements> {
        ScopedEffect(
            raw: CoreEffect.FiberHandle.make().map { handle in
                FiberHandle(raw: try unbox(handle, as: CoreEffect.FiberHandle.self))
            }
        )
    }

    /// Puts `fiber` in the handle at once, interrupting the fiber it held; the fiber leaves the
    /// handle when it ends.
    ///
    /// Setting the fiber the handle already holds changes nothing. With `onlyIfMissing`, a
    /// handle that holds another fiber keeps it and `fiber` is interrupted instead, as it is on a
    /// closed handle. A held fiber's failure fails ``join`` unless it is only interruption; with
    /// `propagatesInterruption`, any failure does unless the handle itself interrupted the fiber.
    public func setSync(
        _ fiber: Fiber<Success, Failure>,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) {
        raw.setSync(
            fiber.raw,
            onlyIfMissing: onlyIfMissing,
            propagatesInterruption: propagatesInterruption
        )
    }

    /// An effect that puts `fiber` in the handle, as
    /// ``setSync(_:onlyIfMissing:propagatesInterruption:)`` does.
    public func set(
        _ fiber: Fiber<Success, Failure>,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(
            raw: raw.set(
                fiber.raw,
                onlyIfMissing: onlyIfMissing,
                propagatesInterruption: propagatesInterruption
            )
            .asVoid
        )
    }

    /// An effect that starts `effect` on a new fiber in the handle, interrupting the fiber it
    /// held, and succeeds with the new fiber; it needs what `effect` needs.
    ///
    /// The fiber has no parent, runs with the current context and is in the handle before it
    /// starts, so concurrent runs with `onlyIfMissing` start at most one fiber. Unless
    /// `startsImmediately` is `false`, it starts at once, on the current thread until it first
    /// suspends. With `onlyIfMissing`, a handle that holds a fiber keeps it, `effect` does not
    /// run and the result is a fiber that ended interrupted. On a closed handle, the current
    /// fiber is interrupted.
    public func run<Requirements>(
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Effect<Success, Failure, Requirements>
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        let options = (onlyIfMissing, propagatesInterruption, startsImmediately)
        return Effect(raw: rawRun(options, effect.raw))
    }

    /// An effect that starts the effect of your own type `effect` on a new fiber in the handle,
    /// as the other `run(onlyIfMissing:propagatesInterruption:startsImmediately:effect:)` does.
    @_disfavoredOverload
    public func run<Body: Effectful>(
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Body
    ) -> Effect<Fiber<Success, Failure>, Never, Body.Requirements>
    where Body.Success == Success, Body.Failure == Failure, Body.ScopeKind == Unscoped {
        let options = (onlyIfMissing, propagatesInterruption, startsImmediately)
        return Effect(raw: rawRun(options, effect.eraseToCoreEffect()))
    }

    private func rawRun(
        _ options: (onlyIfMissing: Bool, propagatesInterruption: Bool, startsImmediately: Bool),
        _ effect: RawEffect
    ) -> RawEffect {
        raw.run(
            onlyIfMissing: options.onlyIfMissing,
            propagatesInterruption: options.propagatesInterruption,
            startsImmediately: options.startsImmediately,
            effect: effect
        )
        .map(typedFiber(Success.self, Failure.self))
    }

    /// An effect that succeeds with the fiber in the handle, or `nil` when it holds none.
    public var current: Effect<Fiber<Success, Failure>?, Never, NoRequirements> {
        Effect(raw: raw.current.map(typedOptionalFiber(Success.self, Failure.self)))
    }

    /// An effect that interrupts the fiber in the handle, if any, and waits for it to end.
    ///
    /// Only the wait is interruptible. A fiber put in the handle meanwhile stays.
    public var clear: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.clear.asVoid)
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the handle
    /// closes, then succeeds.
    public var join: Effect<Void, Failure, NoRequirements> {
        Effect(raw: raw.join.asVoid)
    }

    /// An effect that waits until the fiber in the handle, if any, ends.
    public var awaitEmpty: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.awaitEmpty.asVoid)
    }
}
