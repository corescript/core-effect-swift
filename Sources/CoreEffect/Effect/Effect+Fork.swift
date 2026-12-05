/// How a forked fiber starts.
public struct ForkOptions: Sendable, Equatable {
    /// Whether the child runs on the forking fiber's thread until it first suspends, before the
    /// fork returns, instead of starting on its own task.
    public var startsImmediately: Bool
    /// The interruptibility the child starts with.
    public var interruptibility: ForkInterruptibility

    /// Creates fork options; by default, as in Effect, the child starts on its own task and is
    /// interruptible.
    public init(
        startsImmediately: Bool = false,
        interruptibility: ForkInterruptibility = .interruptible
    ) {
        self.startsImmediately = startsImmediately
        self.interruptibility = interruptibility
    }
}

/// The interruptibility a forked fiber starts with.
public enum ForkInterruptibility: Sendable, Equatable {
    /// The forking fiber's interruptibility where it forks.
    case inherit
    /// Interruptible.
    case interruptible
    /// Uninterruptible.
    case uninterruptible

    func resolve(inheriting interruptible: Bool) -> Bool {
        switch self {
        case .inherit: interruptible
        case .interruptible: true
        case .uninterruptible: false
        }
    }
}

extension Effect {
    /// Starts this effect on a child fiber of the current one and succeeds with its ``Fiber``.
    ///
    /// The child inherits the current context. It is supervised: when the parent finishes, it
    /// interrupts every child still running and waits for them before publishing its own exit.
    public func forkChild(options: ForkOptions = ForkOptions()) -> Effect {
        let effect = self
        return Effect(
            .withLoop { loop in
                .succeed(loop.fork(effect, options: options, supervised: true))
            }
        )
    }

    /// Starts this effect on a fiber with no parent and succeeds with its ``Fiber``.
    ///
    /// The fiber inherits the current context but is not supervised: it outlives the fiber that
    /// forked it.
    public func forkDetached(options: ForkOptions = ForkOptions()) -> Effect {
        let effect = self
        return Effect(
            .withLoop { loop in
                .succeed(loop.fork(effect, options: options, supervised: false))
            }
        )
    }

    /// Starts this effect on a fiber whose lifetime `scope` bounds and succeeds with its
    /// ``Fiber``.
    ///
    /// Closing the scope interrupts the fiber and waits for it. Forking into a closed scope
    /// yields a fiber that is interrupted before it runs.
    public func fork(in scope: Scope, options: ForkOptions = ForkOptions()) -> Effect {
        let effect = self
        return Effect(
            .withLoop { loop in .succeed(loop.fork(effect, in: scope, options: options)) }
        )
    }

    /// Starts this effect on a fiber bound to the current scope, as ``fork(in:options:)`` does.
    public func forkScoped(options: ForkOptions = ForkOptions()) -> Effect {
        let effect = self
        return .withScope { scope, loop in .succeed(loop.fork(effect, in: scope, options: options))
        }
    }
}

extension FiberLoop {
    /// Starts `effect` on a new fiber with this fiber's context, as its child when `supervised`.
    func fork(_ effect: Effect, options: ForkOptions, supervised: Bool) -> Fiber {
        let child = Fiber(parent: supervised ? fiber : nil)
        if supervised { fiber.addChild(child) }
        FiberLoop.launch(
            effect,
            on: child,
            context: context,
            interruptible: options.interruptibility.resolve(inheriting: interruptible),
            startsImmediately: options.startsImmediately,
            detached: !supervised
        )
        return child
    }

    /// Starts `effect` on an unsupervised fiber that closing `scope` interrupts.
    func fork(_ effect: Effect, in scope: Scope, options: ForkOptions) -> Fiber {
        guard !scope.isClosed else {
            let fiber = Fiber(parent: nil)
            fiber.interruptSync(as: self.fiber.id)
            FiberLoop.launch(effect, on: fiber, context: context, interruptible: true)
            return fiber
        }
        let fiber = fork(effect, options: options, supervised: false)
        let key = scope.addFinalizerSync(owner: fiber) { _ in
            .withFiber { current in current === fiber ? .void : fiber.interrupt.asVoid }
        }
        // The scope can close while the child starts, before its finalizer is in place; the
        // child is then interrupted as if the scope had closed after, as in Effect's `forkIn`.
        guard let key else {
            fiber.interruptSync(as: self.fiber.id)
            return fiber
        }
        fiber.addObserver { _ in scope.removeFinalizerSync(key) }
        return fiber
    }
}
