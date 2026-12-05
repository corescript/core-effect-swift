import Synchronization

extension ManagedRuntime {
    /// The runtimes whose disposal the current fiber is running, as a `Set<ObjectIdentifier>`.
    ///
    /// A disposal adds its runtime to the set it inherits, so a finalizer that disposes another
    /// runtime still belongs to the outer disposals, and disposing a runtime again from inside its
    /// own disposal returns at once. It is never provided to a layer build: finalizers of layers
    /// shared through a memo map run with the build context of the runtime that built them, which
    /// may not be the runtime disposing them.
    private static let disposingRuntimes = Reference("effect/ManagedRuntime/DisposingRuntimes") {
        Set<ObjectIdentifier>()
    }

    private enum Disposal {
        /// This call disposes the runtime; it exempts these `fiberScope` keys of its own lineage.
        case started(Deferred, exempt: [Int], interruptsBuild: Fiber?)
        /// Another call is disposing it; `byManagedFiber` when the caller descends from a fiber
        /// the runtime started, which the disposal may be waiting for.
        case inProgress(Deferred, byManagedFiber: Bool)
    }

    /// An effect that disposes the runtime and succeeds once its layer's resources are released;
    /// it fails only if a finalizer does.
    ///
    /// The first disposal runs uninterruptibly to the end: it interrupts every fiber the runtime
    /// started and waits for them, except the disposing fiber and its ancestors, then closes the
    /// layer's scope. A build that disposes its own runtime is interrupted once the disposal
    /// ends. A later disposal waits for the first, unless it runs inside that disposal or on a
    /// fiber the runtime started, which the first may be waiting for; those return at once.
    public var disposeEffect: Effect {
        Effect(
            .withLoop { loop in
                let disposing = loop.context[Self.disposingRuntimes] as? Set<ObjectIdentifier> ?? []
                switch self.beginDisposal(from: loop.fiber.lineage) {
                case .inProgress(let done, let byManagedFiber):
                    if byManagedFiber || disposing.contains(ObjectIdentifier(self)) { return .void }
                    return done.awaitValue
                case .started(let done, let exempt, let build):
                    loop.enterUninterruptible()
                    for key in exempt { self.fiberScope.removeFinalizerSync(key) }
                    if let build { build.interruptSync(as: build.id) }
                    return self.scope.close(.void)
                        .locally(Self.disposingRuntimes, disposing.union([ObjectIdentifier(self)]))
                        .ensuring(done.complete(with: .void))
                }
            }
        )
    }

    /// Disposes the runtime as ``disposeEffect`` does and returns once it is disposed; a failing
    /// finalizer has no caller to report to, and the scope still runs every finalizer.
    public func dispose() async {
        _ = await Effect.runExit(disposeEffect, executor: executor)
    }

    private func beginDisposal(from lineage: [Fiber]) -> Disposal {
        state.withLock { state in
            if let done = state.disposal {
                let managed = lineage.contains { state.managed[$0.id] != nil || $0 === state.build }
                return .inProgress(done, byManagedFiber: managed)
            }
            let done = Deferred()
            state.disposal = done
            state.context = nil
            let exempt = lineage.compactMap { state.managed[$0.id] }
            let build = lineage.first { $0 === state.build }
            return .started(done, exempt: exempt, interruptsBuild: build)
        }
    }
}

extension Fiber {
    /// The fiber and its supervising ancestors, nearest first.
    fileprivate var lineage: [Fiber] {
        var lineage = [self]
        while let parent = lineage[lineage.count - 1].state.withLock({ $0.parent }) {
            lineage.append(parent)
        }
        return lineage
    }
}
