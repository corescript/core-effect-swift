import CoreEffect

/// A running effect: a lightweight thread of execution backed by a Swift task.
///
/// A fiber is not an effect itself; its effects (``join``, ``awaitExit``, ``interrupt``) wait
/// for it or stop it.
public final class Fiber<Success: Sendable, Failure: Error>: Sendable {
    let raw: RawFiber

    init(raw: RawFiber) {
        self.raw = raw
    }

    /// The fiber's ID, unique and increasing in the order fibers are created.
    public var id: Int { raw.id }

    /// The fiber's exit, or `nil` while it is running.
    public func poll() -> Exit<Success, Failure>? {
        raw.poll().map(Exit.init(raw:))
    }

    /// An effect that waits for the fiber and succeeds with its ``Exit``; never fails.
    ///
    /// Interrupting the wait stops only the wait, not the fiber.
    public var awaitExit: Effect<Exit<Success, Failure>, Never, NoRequirements> {
        Effect(raw: Fiber.typedExit(raw.await))
    }

    /// An effect that waits for the fiber and succeeds or fails exactly as it did.
    public var join: Effect<Success, Failure, NoRequirements> {
        Effect(raw: raw.join.map { try unbox($0, as: Success.self) })
    }

    /// An effect that interrupts the fiber as the current fiber, waits until it has finished,
    /// finalizers included, and succeeds with its ``Exit``.
    public var interrupt: Effect<Exit<Success, Failure>, Never, NoRequirements> {
        Effect(raw: Fiber.typedExit(raw.interrupt))
    }

    /// An effect that interrupts the fiber as the fiber with ID `fiberID`, or as Swift task
    /// cancellation when `nil`, waits until it has finished and succeeds with its ``Exit``.
    public func interrupt(as fiberID: Int?) -> Effect<Exit<Success, Failure>, Never, NoRequirements>
    {
        Effect(raw: Fiber.typedExit(raw.interrupt(as: fiberID)))
    }

    /// An effect that interrupts the fiber as the current fiber without waiting for it.
    public var interruptFork: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.interruptFork)
    }

    /// An effect that waits for every fiber and succeeds with their exits, in order.
    public static func awaitAll(
        _ fibers: [Fiber]
    ) -> Effect<[Exit<Success, Failure>], Never, NoRequirements> {
        Effect(
            raw: RawFiber.awaitAll(fibers.map(\.raw)).map { exits in
                try unbox(exits, as: [Any].self).map { exit in
                    Exit<Success, Failure>(raw: try unbox(exit, as: RawExit.self))
                }
            }
        )
    }

    /// An effect that waits for every fiber and succeeds with their values, in order, or fails
    /// as the first of them to fail does, as soon as it does.
    public static func joinAll(_ fibers: [Fiber]) -> Effect<[Success], Failure, NoRequirements> {
        Effect(
            raw: RawFiber.joinAll(fibers.map(\.raw)).map { values in
                try unbox(values, as: [Any].self).map { try unbox($0, as: Success.self) }
            }
        )
    }

    /// An effect that interrupts every fiber as the current fiber, then waits for all of them.
    public static func interruptAll(_ fibers: [Fiber]) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: RawFiber.interruptAll(fibers.map(\.raw)))
    }

    /// An effect that interrupts every fiber as the fiber with ID `fiberID`, or as Swift task
    /// cancellation when `nil`, then waits for all of them.
    public static func interruptAll(
        _ fibers: [Fiber],
        as fiberID: Int?
    ) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: RawFiber.interruptAll(fibers.map(\.raw), as: fiberID))
    }

    private static func typedExit(_ effect: RawEffect) -> RawEffect {
        effect.map { exit in Exit<Success, Failure>(raw: try unbox(exit, as: RawExit.self)) }
    }
}

extension Effectful {
    func rawFork(_ fork: (RawEffect) -> RawEffect) -> RawEffect where Success: Sendable {
        fork(eraseToCoreEffect()).map { fiber in
            Fiber<Success, Failure>(raw: try unbox(fiber, as: RawFiber.self))
        }
    }
}
