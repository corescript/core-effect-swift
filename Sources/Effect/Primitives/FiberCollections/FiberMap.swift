import CoreEffect

/// Fibers managed by key inside one scope, as Effect's `FiberMap`.
///
/// Each key holds at most one fiber: setting a key that holds another fiber interrupts that
/// one, unless the set asks for `onlyIfMissing`. A fiber leaves the map when it ends, and closing
/// the scope the map was made in interrupts every fiber the map still owns, replaced fibers that
/// are still being interrupted included. The first typed failure of a held fiber fails ``join``.
public final class FiberMap<Key: Hashable & Sendable, Success: Sendable, Failure: Error>: Sendable {
    let raw: CoreEffect.FiberMap

    init(raw: CoreEffect.FiberMap) {
        self.raw = raw
    }

    /// A scoped effect that creates an empty map and succeeds with it.
    ///
    /// Closing the scope closes the map: it interrupts every fiber the map owns, waits for them,
    /// and ends ``join``. A closed map holds nothing.
    public static func make() -> ScopedEffect<FiberMap, Never, NoRequirements> {
        ScopedEffect(
            raw: CoreEffect.FiberMap.make().map { map in
                FiberMap(raw: try unbox(map, as: CoreEffect.FiberMap.self))
            }
        )
    }

    /// Puts `fiber` under `key` at once, interrupting the fiber the key held; the fiber leaves
    /// the map when it ends.
    ///
    /// Setting the fiber the key already holds changes nothing. With `onlyIfMissing`, a key that
    /// holds another fiber keeps it and `fiber` is interrupted instead, as it is on a closed map.
    /// A held fiber's failure fails ``join`` unless it is only interruption; with
    /// `propagatesInterruption`, any failure does unless the map itself interrupted the fiber.
    public func setSync(
        _ fiber: Fiber<Success, Failure>,
        forKey key: Key,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) {
        raw.setSync(
            fiber.raw,
            forKey: key,
            onlyIfMissing: onlyIfMissing,
            propagatesInterruption: propagatesInterruption
        )
    }

    /// An effect that puts `fiber` under `key`, as
    /// ``setSync(_:forKey:onlyIfMissing:propagatesInterruption:)`` does.
    public func set(
        _ fiber: Fiber<Success, Failure>,
        forKey key: Key,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(
            raw: raw.set(
                fiber.raw,
                forKey: key,
                onlyIfMissing: onlyIfMissing,
                propagatesInterruption: propagatesInterruption
            )
            .asVoid
        )
    }

    /// An effect that starts `effect` on a new fiber under `key`, interrupting the fiber the key
    /// held, and succeeds with the new fiber; it needs what `effect` needs.
    ///
    /// The fiber has no parent, runs with the current context and is in the map before it
    /// starts, so concurrent runs with `onlyIfMissing` start at most one fiber per key. Unless
    /// `startsImmediately` is `false`, it starts at once, on the current thread until it first
    /// suspends. With `onlyIfMissing`, a key that holds a fiber keeps it, `effect` does not run
    /// and the result is a fiber that ended interrupted. On a closed map, the current fiber is
    /// interrupted.
    public func run<Requirements>(
        forKey key: Key,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Effect<Success, Failure, Requirements>
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        let options = (onlyIfMissing, propagatesInterruption, startsImmediately)
        return Effect(raw: rawRun(forKey: key, options, effect.raw))
    }

    /// An effect that starts the effect of your own type `effect` on a new fiber under `key`, as
    /// the other `run(forKey:onlyIfMissing:propagatesInterruption:startsImmediately:effect:)`
    /// does.
    @_disfavoredOverload
    public func run<Body: Effectful>(
        forKey key: Key,
        onlyIfMissing: Bool = false,
        propagatesInterruption: Bool = false,
        startsImmediately: Bool = true,
        effect: Body
    ) -> Effect<Fiber<Success, Failure>, Never, Body.Requirements>
    where Body.Success == Success, Body.Failure == Failure, Body.ScopeKind == Unscoped {
        let options = (onlyIfMissing, propagatesInterruption, startsImmediately)
        return Effect(raw: rawRun(forKey: key, options, effect.eraseToCoreEffect()))
    }

    private func rawRun(
        forKey key: Key,
        _ options: (onlyIfMissing: Bool, propagatesInterruption: Bool, startsImmediately: Bool),
        _ effect: RawEffect
    ) -> RawEffect {
        raw.run(
            forKey: key,
            onlyIfMissing: options.onlyIfMissing,
            propagatesInterruption: options.propagatesInterruption,
            startsImmediately: options.startsImmediately,
            effect: effect
        )
        .map(typedFiber(Success.self, Failure.self))
    }

    /// An effect that succeeds with the fiber under `key`, or `nil` when the key holds none.
    public func fiber(forKey key: Key) -> Effect<Fiber<Success, Failure>?, Never, NoRequirements> {
        Effect(raw: raw.fiber(forKey: key).map(typedOptionalFiber(Success.self, Failure.self)))
    }

    /// An effect that succeeds with whether `key` holds a fiber.
    public func contains(key: Key) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.contains(key: key), as: Bool.self)
    }

    /// An effect that interrupts the fiber under `key`, if any, and waits for it to end; the
    /// fiber leaves the map as it does.
    public func remove(forKey key: Key) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.remove(forKey: key).asVoid)
    }

    /// An effect that interrupts every fiber under a key and waits for them to end; the map
    /// stays open.
    public var clear: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.clear.asVoid)
    }

    /// An effect that succeeds with the number of keys that hold a fiber.
    public var count: Effect<Int, Never, NoRequirements> {
        typed(raw.count, as: Int.self)
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the map
    /// closes, then succeeds.
    public var join: Effect<Void, Failure, NoRequirements> {
        Effect(raw: raw.join.asVoid)
    }

    /// An effect that waits until no key holds a fiber or the map is closed.
    public var awaitEmpty: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.awaitEmpty.asVoid)
    }
}
