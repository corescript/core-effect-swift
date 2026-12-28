import CoreEffect

// Finalizers run uninterruptibly once the effect has ended, however it ended; a finalizer that
// dies adds its defect to the effect's cause.

extension Effectful {
    func rawOnExit<CleanupRequirements>(
        _ cleanup:
            @escaping @Sendable (Exit<Success, Failure>) -> Effect<Void, Never, CleanupRequirements>
    ) -> RawEffect {
        eraseToCoreEffect().onExit { exit in cleanup(Exit(raw: exit)).raw }
    }

    func rawOnInterrupt<CleanupRequirements>(
        _ cleanup: @escaping @Sendable (Set<Int>) -> Effect<Void, Never, CleanupRequirements>
    ) -> RawEffect {
        eraseToCoreEffect().onInterrupt { interruptors in cleanup(interruptors).raw }
    }

    func rawOnError<CleanupRequirements>(
        _ cleanup: @escaping @Sendable (Cause<Failure>) -> Effect<Void, Never, CleanupRequirements>
    ) -> RawEffect {
        eraseToCoreEffect().onError { cause in cleanup(Cause(raw: cause)).raw }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs `finalizer` after the effect, however it ends, keeping the effect's outcome.
    public func ensuring(
        _ finalizer: Effect<Void, Never, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().ensuring(finalizer.raw))
    }

    /// Runs the finalizer `cleanup` builds from the effect's ``Exit`` after the effect.
    public func onExit(
        _ cleanup: @escaping @Sendable (Exit<Success, Failure>) -> Effect<Void, Never, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnExit(cleanup))
    }

    /// Runs the finalizer `cleanup` builds from the IDs of the interrupting fibers when the
    /// effect is interrupted.
    public func onInterrupt(
        _ cleanup: @escaping @Sendable (Set<Int>) -> Effect<Void, Never, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnInterrupt(cleanup))
    }

    /// Runs the finalizer `cleanup` builds from the cause when the effect fails.
    public func onError(
        _ cleanup: @escaping @Sendable (Cause<Failure>) -> Effect<Void, Never, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawOnError(cleanup))
    }

    /// Runs the effect uninterruptibly: an interruption requested meanwhile takes effect when it
    /// ends.
    public var uninterruptible: Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().uninterruptible)
    }

    /// Runs the effect interruptibly, even inside an uninterruptible region.
    public var interruptible: Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().interruptible)
    }

    /// Runs the effect on a detached fiber, so that interrupting the caller returns at once while
    /// the effect is interrupted in the background.
    public var disconnect: Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().disconnect)
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs `finalizer` after the effect, however it ends, keeping the effect's outcome.
    public func ensuring(
        _ finalizer: Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().ensuring(finalizer.raw))
    }

    /// Runs the finalizer `cleanup` builds from the effect's ``Exit`` after the effect.
    public func onExit(
        _ cleanup: @escaping @Sendable (Exit<Success, Failure>) -> Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnExit(cleanup))
    }

    /// Runs the finalizer `cleanup` builds from the IDs of the interrupting fibers when the
    /// effect is interrupted.
    public func onInterrupt(
        _ cleanup: @escaping @Sendable (Set<Int>) -> Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnInterrupt(cleanup))
    }

    /// Runs the finalizer `cleanup` builds from the cause when the effect fails.
    public func onError(
        _ cleanup: @escaping @Sendable (Cause<Failure>) -> Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawOnError(cleanup))
    }

    /// Runs the effect uninterruptibly.
    public var uninterruptible: ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().uninterruptible)
    }

    /// Runs the effect interruptibly, even inside an uninterruptible region.
    public var interruptible: ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().interruptible)
    }

    /// Runs the scoped effect on a detached fiber, so that interrupting the caller returns at
    /// once while the effect is interrupted in the background.
    public var disconnect: ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().disconnect)
    }
}

/// Restores, inside `Effect.uninterruptibleMask(_:)`, the interruptibility in force where the
/// mask was entered.
public struct InterruptibilityRestorer: Sendable {
    let restore: @Sendable (RawEffect) -> RawEffect

    /// Runs `effect` with the interruptibility in force where the mask was entered.
    public func callAsFunction<Success, Failure, Requirements>(
        _ effect: Effect<Success, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: restore(effect.raw))
    }

    /// Runs the scoped `effect` with the interruptibility in force where the mask was entered.
    public func callAsFunction<Success, Failure, Requirements>(
        _ effect: ScopedEffect<Success, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: restore(effect.raw))
    }
}

extension Effect {
    /// Runs the effect `body` builds uninterruptibly, passing it `restore`, which runs an effect
    /// with the interruptibility in force where the mask was entered.
    public static func uninterruptibleMask(
        _ body: @escaping @Sendable (_ restore: InterruptibilityRestorer) -> Effect
    ) -> Effect {
        Effect(
            raw: .uninterruptibleMask { restore in
                body(InterruptibilityRestorer(restore: restore)).raw
            }
        )
    }
}

extension ScopedEffect {
    /// Runs the scoped effect `body` builds uninterruptibly, passing it `restore`, which runs an
    /// effect with the interruptibility in force where the mask was entered.
    public static func uninterruptibleMask(
        _ body: @escaping @Sendable (_ restore: InterruptibilityRestorer) -> ScopedEffect
    ) -> ScopedEffect {
        ScopedEffect(
            raw: .uninterruptibleMask { restore in
                body(InterruptibilityRestorer(restore: restore)).raw
            }
        )
    }
}
