/// What ``FiberSet``, ``FiberMap`` and ``FiberHandle`` share: how they start, interrupt and
/// observe the fibers they hold.
enum FiberCollection {
    /// The fiber ID a collection interrupts its own fibers as, so that `propagatesInterruption`
    /// can tell those interruptions from external ones, as Effect's `internalFiberId`.
    static let internalFiberID = -1

    /// A fiber that ended interrupted before it ran, which a run rejected by `onlyIfMissing` or
    /// by a closed ``FiberSet`` succeeds with instead of starting the effect.
    static let interruptedFiber: Fiber = {
        let fiber = Fiber(parent: nil)
        fiber.complete(.interrupt(fiberID: fiber.id))
        return fiber
    }()

    /// Whether a held fiber's `exit` fails the collection's `join`: a failure that is not only
    /// interruption, or with `propagatesInterruption` any failure the collection itself did not
    /// cause by interrupting the fiber.
    static func failsJoin(_ exit: Exit, propagatesInterruption: Bool) -> Bool {
        guard case .failure(let cause) = exit else { return false }
        if propagatesInterruption { return !cause.interruptors.contains(internalFiberID) }
        return !cause.hasInterruptsOnly
    }

    /// Starts `effect` on `fiber`, a fiber with no parent that the collection already holds,
    /// with the context of the forking fiber's loop, interruptible.
    static func launch(
        _ effect: Effect,
        on fiber: Fiber,
        from loop: FiberLoop,
        startsImmediately: Bool
    ) {
        FiberLoop.launch(
            effect,
            on: fiber,
            context: loop.context,
            interruptible: true,
            startsImmediately: startsImmediately,
            detached: true
        )
    }
}
