import CoreEffect

/// Fibers managed together inside one scope, as Effect's `FiberSet`.
///
/// A fiber leaves the set when it ends, and closing the scope the set was made in interrupts
/// every fiber still in it. One fiber's success or failure neither interrupts the others nor
/// closes the set, but the first typed failure of a held fiber fails ``join``.
public final class FiberSet<Success: Sendable, Failure: Error>: Sendable {
    let raw: CoreEffect.FiberSet

    init(raw: CoreEffect.FiberSet) {
        self.raw = raw
    }

    /// A scoped effect that creates an empty set and succeeds with it.
    ///
    /// Closing the scope closes the set: it interrupts the fibers the set still holds, waits for
    /// them, and ends ``join``. A closed set holds nothing.
    public static func make() -> ScopedEffect<FiberSet, Never, NoRequirements> {
        ScopedEffect(
            raw: CoreEffect.FiberSet.make().map { set in
                FiberSet(raw: try unbox(set, as: CoreEffect.FiberSet.self))
            }
        )
    }

    /// Adds `fiber` to the set at once; the fiber leaves the set when it ends.
    ///
    /// A closed set interrupts `fiber` instead. A held fiber's failure fails ``join`` unless it
    /// is only interruption; with `propagatesInterruption`, any failure does unless the set
    /// itself interrupted the fiber.
    public func addSync(_ fiber: Fiber<Success, Failure>, propagatesInterruption: Bool = false) {
        raw.addSync(fiber.raw, propagatesInterruption: propagatesInterruption)
    }

    /// An effect that adds `fiber` to the set, as ``addSync(_:propagatesInterruption:)`` does.
    public func add(
        _ fiber: Fiber<Success, Failure>,
        propagatesInterruption: Bool = false
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.add(fiber.raw, propagatesInterruption: propagatesInterruption).asVoid)
    }

    /// An effect that starts `effect` on a new fiber in the set and succeeds with the fiber; it
    /// needs what `effect` needs.
    ///
    /// The fiber has no parent, runs with the current context and is in the set before it
    /// starts. Unless `startsImmediately` is `false`, it starts at once, on the current thread
    /// until it first suspends. On a closed set, `effect` does not run and the result is a fiber
    /// that ended interrupted.
    public func run<Requirements>(
        _ effect: Effect<Success, Failure, Requirements>,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        Effect(raw: rawRun(effect.raw, propagatesInterruption, startsImmediately))
    }

    /// An effect that starts the effect of your own type `effect` on a new fiber in the set, as
    /// the other `run(_:propagatesInterruption:startsImmediately:)` does.
    @_disfavoredOverload
    public func run<Body: Effectful>(
        _ effect: Body,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true
    ) -> Effect<Fiber<Success, Failure>, Never, Body.Requirements>
    where Body.Success == Success, Body.Failure == Failure, Body.ScopeKind == Unscoped {
        Effect(raw: rawRun(effect.eraseToCoreEffect(), propagatesInterruption, startsImmediately))
    }

    private func rawRun(
        _ effect: RawEffect,
        _ propagatesInterruption: Bool,
        _ startsImmediately: Bool
    ) -> RawEffect {
        raw.run(
            effect,
            propagatesInterruption: propagatesInterruption,
            startsImmediately: startsImmediately
        )
        .map(typedFiber(Success.self, Failure.self))
    }

    /// An effect that succeeds with the number of fibers in the set.
    public var count: Effect<Int, Never, NoRequirements> {
        typed(raw.count, as: Int.self)
    }

    /// An effect that interrupts every fiber in the set and waits for them to end; the set stays
    /// open.
    public var clear: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.clear.asVoid)
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the set
    /// closes, then succeeds.
    public var join: Effect<Void, Failure, NoRequirements> {
        Effect(raw: raw.join.asVoid)
    }

    /// An effect that waits until the set is empty or closed.
    public var awaitEmpty: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.awaitEmpty.asVoid)
    }
}
