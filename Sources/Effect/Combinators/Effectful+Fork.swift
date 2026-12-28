import CoreEffect

extension Effectful where ScopeKind == Unscoped, Success: Sendable {
    /// Starts the effect on a child fiber of the current one and succeeds with its ``Fiber``.
    ///
    /// The child inherits the current context. It is supervised: when the parent finishes, it
    /// interrupts every child still running and waits for them.
    public func forkChild(
        options: ForkOptions = ForkOptions()
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        Effect(raw: rawFork { $0.forkChild(options: options.raw) })
    }

    /// Starts the effect on a fiber with no parent, which outlives the fiber that forked it.
    public func forkDetached(
        options: ForkOptions = ForkOptions()
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        Effect(raw: rawFork { $0.forkDetached(options: options.raw) })
    }

    /// Starts the effect on a fiber that closing `scope` interrupts and waits for.
    public func fork(
        in scope: some Scope,
        options: ForkOptions = ForkOptions()
    ) -> Effect<Fiber<Success, Failure>, Never, Requirements> {
        let effect = eraseToCoreEffect()
        return Effect(
            raw: scope.rawScope.flatMap { scope in
                effect.fork(in: try unbox(scope, as: RawScope.self), options: options.raw)
            }
            .map { Fiber<Success, Failure>(raw: try unbox($0, as: RawFiber.self)) }
        )
    }

    /// Starts the effect on a fiber bound to the current scope; closing the scope interrupts it.
    public func forkScoped(
        options: ForkOptions = ForkOptions()
    ) -> ScopedEffect<Fiber<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawFork { $0.forkScoped(options: options.raw) })
    }
}

extension Effectful where ScopeKind == Scoped, Success: Sendable {
    /// Starts the scoped effect on a child fiber of the current one, in the current scope, and
    /// succeeds with its ``Fiber``.
    public func forkChild(
        options: ForkOptions = ForkOptions()
    ) -> ScopedEffect<Fiber<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawFork { $0.forkChild(options: options.raw) })
    }

    /// Starts the scoped effect on a fiber with no parent, which outlives the fiber that forked
    /// it; its finalizers still go to the current scope.
    public func forkDetached(
        options: ForkOptions = ForkOptions()
    ) -> ScopedEffect<Fiber<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawFork { $0.forkDetached(options: options.raw) })
    }

    /// Starts the scoped effect on a fiber that closing `scope` interrupts and waits for; its
    /// finalizers still go to the current scope.
    public func fork(
        in scope: some Scope,
        options: ForkOptions = ForkOptions()
    ) -> ScopedEffect<Fiber<Success, Failure>, Never, Requirements> {
        let effect = eraseToCoreEffect()
        return ScopedEffect(
            raw: scope.rawScope.flatMap { scope in
                effect.fork(in: try unbox(scope, as: RawScope.self), options: options.raw)
            }
            .map { Fiber<Success, Failure>(raw: try unbox($0, as: RawFiber.self)) }
        )
    }

    /// Starts the scoped effect on a fiber bound to the current scope, which it also adds its
    /// finalizers to.
    public func forkScoped(
        options: ForkOptions = ForkOptions()
    ) -> ScopedEffect<Fiber<Success, Failure>, Never, Requirements> {
        ScopedEffect(raw: rawFork { $0.forkScoped(options: options.raw) })
    }
}
