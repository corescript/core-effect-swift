extension Effect {
    /// Runs `finalizer` after this effect, however it ends, keeping this effect's outcome unless
    /// the finalizer fails.
    ///
    /// The finalizer runs uninterruptibly. If both fail, the causes combine, with failures turned
    /// into defects when a defect is among them.
    public func ensuring(_ finalizer: Effect) -> Effect {
        onExit { _ in finalizer }
    }

    /// Runs the finalizer `cleanup` builds from this effect's ``Exit`` after this effect, however
    /// it ends, uninterruptibly.
    public func onExit(_ cleanup: @escaping @Sendable (Exit) throws -> Effect) -> Effect {
        Effect(.onExit(cleanup, keepsInterruptibility: false), child: self)
    }

    /// Runs the finalizer `cleanup` builds from the IDs of the interrupting fibers when this
    /// effect is interrupted.
    public func onInterrupt(_ cleanup: @escaping @Sendable (Set<Int>) throws -> Effect) -> Effect {
        onExit { exit in
            guard let cause = exit.cause, cause.hasInterrupts else { return .void }
            return try cleanup(cause.interruptors)
        }
    }

    /// Runs the finalizer `cleanup` builds from the cause when this effect fails.
    public func onError(_ cleanup: @escaping @Sendable (Cause) throws -> Effect) -> Effect {
        onExit { exit in
            guard let cause = exit.cause else { return .void }
            return try cleanup(cause)
        }
    }

    /// Acquires a resource uninterruptibly, uses it, and releases it however the use ends.
    ///
    /// `use` runs interruptibly unless the caller is uninterruptible; `release` receives the
    /// resource and the use's ``Exit`` and always runs, uninterruptibly, once `acquire`
    /// succeeded.
    public static func acquireUseRelease(
        acquire: Effect,
        release: @escaping @Sendable (Any, Exit) throws -> Effect,
        use: @escaping @Sendable (Any) throws -> Effect
    ) -> Effect {
        .uninterruptibleMask { restore in
            acquire.flatMap { resource in
                let resource = Box(resource)
                let used = Effect.suspend { restore(try use(resource.value)) }
                return Effect(
                    .onExit(
                        { exit in try release(resource.value, exit) },
                        keepsInterruptibility: true
                    ),
                    child: used
                )
            }
        }
    }
}
