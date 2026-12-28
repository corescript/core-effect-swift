import Synchronization

/// Runs effects with the services of a layer, built once on first use and released by
/// ``dispose()``.
///
/// The layer builds lazily, when the first run or ``contextEffect`` needs it, and only once:
/// concurrent runs wait for the same build. Its context, or its failure, is kept for every later
/// run. Disposing interrupts the fibers the runtime started and waits for them, then closes the
/// layer's scope, which releases its resources in reverse order of acquisition; runs started
/// afterwards die with a ``RuntimeDisposedDefect``.
public final class ManagedRuntime: Sendable {
    /// The memo map the layer builds with; runtimes sharing a memo map share the layers in it.
    public let memoMap: MemoMap
    let layer: Layer
    let executor: (any TaskExecutor)?
    let scope = Scope(strategy: .sequential)
    /// Owns the layer's resources; it closes after `fiberScope`.
    let layerScope: Scope
    /// Interrupts the fibers the runtime started, before the layer's resources are released.
    let fiberScope: Scope
    let state = Mutex(State())

    struct State {
        var build: Fiber?
        var context: Context?
        var disposal: Deferred?
        /// The key of each running fiber the runtime started in `fiberScope`, by fiber ID.
        var managed: [Int: Int] = [:]
    }

    /// Creates a runtime for the services `layer` builds, running its fibers on `executor`, or on
    /// Swift's global cooperative pool when it is `nil`, and building with `memoMap`.
    public init(layer: Layer, executor: (any TaskExecutor)? = nil, memoMap: MemoMap = MemoMap()) {
        self.layer = layer
        self.executor = executor
        self.memoMap = memoMap
        layerScope = scope.forkSync(strategy: .sequential)
        fiberScope = scope.forkSync(strategy: .parallel)
    }

    /// An effect that succeeds with the layer's ``Context``, building it if no run has, or fails
    /// as the build did.
    public var contextEffect: Effect {
        Effect(
            .withLoop { loop in
                let claim = self.state.withLock { state -> (build: Fiber, isNew: Bool)? in
                    guard state.disposal == nil else { return nil }
                    return self.claimBuild(&state)
                }
                guard let claim else { return .die(RuntimeDisposedDefect()) }
                // The build starts on the requesting thread, so a synchronous run can use it.
                if claim.isNew { self.launchBuild(claim.build, loop.executor, immediately: true) }
                return claim.build.join
            }
        )
    }

    /// Starts `effect` with the runtime's services on a new root fiber and returns the fiber at
    /// once; disposing the runtime interrupts it.
    public func runFork(_ effect: Effect) -> Fiber {
        let fiber = Fiber(parent: nil)
        let (program, services) = prepare(effect, on: fiber, buildsImmediately: false)
        let context = Self.rootContext(executor, services: services)
        FiberLoop.launch(program, on: fiber, context: context, interruptible: true)
        fiber.addObserver { _ in self.forget(fiber) }
        return fiber
    }

    /// Runs `effect` with the runtime's services on a new root fiber and returns its exit once
    /// the fiber has finished.
    ///
    /// Cancelling the calling Swift task interrupts the fiber, as Swift task cancellation, and
    /// still waits for it, as ``Effect/runExit(_:executor:context:)`` does.
    public func runExit(_ effect: Effect) async -> Exit {
        let fiber = runFork(effect)
        return await withTaskCancellationHandler {
            await fiber.awaitExit()
        } onCancel: {
            fiber.interruptSync(as: nil)
        }
    }

    /// Runs `effect` as ``runExit(_:)`` does and returns its value, or throws its failure as
    /// ``Exit/value()`` does.
    public func run(_ effect: Effect) async throws -> Any {
        try await runExit(effect).value()
    }

    /// Runs `effect` with the runtime's services synchronously on the calling thread, as
    /// ``Effect/runSyncExit(_:executor:context:)`` does, building the layer there if no run has.
    ///
    /// A run that cannot finish synchronously still belongs to the runtime: disposing it
    /// interrupts the run's fiber and waits for its finalizers before releasing the layer.
    public func runSyncExit(_ effect: Effect) -> Exit {
        let fiber = Fiber(parent: nil)
        let (program, services) = prepare(effect, on: fiber, buildsImmediately: true)
        let exit = Effect.runSyncExit(program, on: fiber, executor: executor, context: services)
        fiber.addObserver { _ in self.forget(fiber) }
        return exit
    }

    /// Runs `effect` as ``runSyncExit(_:)`` does and returns its value, or throws its failure as
    /// ``Exit/value()`` does.
    public func runSync(_ effect: Effect) throws -> Any {
        try runSyncExit(effect).value()
    }

    /// Adds `fiber` to the fibers disposal interrupts and waits for, and returns the program it
    /// runs `effect` with and the services it starts with.
    ///
    /// The fiber claims the build before it starts, so that a disposal beginning before it runs
    /// interrupts it like any other run instead of finding the runtime disposed. A build this
    /// call starts runs on the calling thread when `buildsImmediately`, so that a synchronous
    /// run can use it.
    private func prepare(
        _ effect: Effect,
        on fiber: Fiber,
        buildsImmediately: Bool
    ) -> (program: Effect, services: Context) {
        let start = state.withLock { state -> Start in
            guard state.disposal == nil else { return .disposed }
            manage(fiber, &state)
            if let context = state.context { return .cached(context) }
            let claim = claimBuild(&state)
            return .building(claim.build, isNew: claim.isNew)
        }
        switch start {
        case .disposed:
            return (.die(RuntimeDisposedDefect()), Context())
        case .cached(let context):
            return (effect, context)
        case .building(let build, let isNew):
            if isNew { launchBuild(build, executor, immediately: buildsImmediately) }
            let program = build.join.flatMap { context in
                effect.providingContext(try Box(context).unbox(as: Context.self))
            }
            return (program, Context())
        }
    }

    private enum Start {
        case disposed
        case cached(Context)
        case building(Fiber, isNew: Bool)
    }

    /// The fiber building the layer, created on first use.
    private func claimBuild(_ state: inout State) -> (build: Fiber, isNew: Bool) {
        if let build = state.build { return (build, false) }
        let build = Fiber(parent: nil)
        state.build = build
        manage(build, &state)
        return (build, true)
    }

    /// Adds `fiber` to the fibers disposal interrupts and waits for.
    private func manage(_ fiber: Fiber, _ state: inout State) {
        guard let key = fiberScope.addFinalizerSync(owner: fiber, Self.interrupt(fiber)) else {
            return
        }
        state.managed[fiber.id] = key
    }

    private func launchBuild(
        _ fiber: Fiber,
        _ executor: (any TaskExecutor)?,
        immediately: Bool
    ) {
        let build = Layer.build(layer, in: layerScope, memoMap: memoMap).tap { context in
            let context = try Box(context).unbox(as: Context.self)
            return .sync { self.cache(context) }
        }
        FiberLoop.launch(
            build,
            on: fiber,
            context: Self.rootContext(self.executor ?? executor, services: Context()),
            interruptible: true,
            startsImmediately: immediately,
            detached: true
        )
        fiber.addObserver { _ in self.forget(fiber) }
    }

    private func cache(_ context: Context) {
        state.withLock { state in
            guard state.disposal == nil else { return }
            state.context = context
        }
    }

    private func forget(_ fiber: Fiber) {
        guard let key = state.withLock({ $0.managed.removeValue(forKey: fiber.id) }) else { return }
        fiberScope.removeFinalizerSync(key)
    }

    /// The context a root fiber starts with: `services`, preferring `executor` when it is set.
    private static func rootContext(_ executor: (any TaskExecutor)?, services: Context) -> Context {
        guard let executor else { return services }
        return services.adding(References.scheduler, Scheduler(executor: executor))
    }

    /// The `fiberScope` finalizer that interrupts `fiber` and waits for it.
    private static func interrupt(_ fiber: Fiber) -> @Sendable (Exit) -> Effect {
        { _ in .withFiber { current in current === fiber ? .void : fiber.interrupt.asVoid } }
    }
}

/// The defect raised when an effect runs on a ``ManagedRuntime`` that was disposed.
public struct RuntimeDisposedDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// Creates the defect.
    public init() {}

    /// A sentence saying the runtime was disposed.
    public var description: String {
        "ManagedRuntime disposed"
    }
}
