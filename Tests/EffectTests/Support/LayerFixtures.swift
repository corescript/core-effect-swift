import Effect

// The modules of upstream `Layer.test.ts`: three services whose layers record their
// acquisition and release, so tests can assert the order layers build and release in.

@Service("tests/ModuleOne")
protocol ModuleOne: Sendable {
    func one() -> Effect<Int, Never, NoRequirements>
}

@Service("tests/ModuleTwo")
protocol ModuleTwo: Sendable {
    func two() -> Effect<Int, Never, NoRequirements>
}

@Service("tests/ModuleThree")
protocol ModuleThree: Sendable {
    func three() -> Effect<Int, Never, NoRequirements>
}

struct LiveModuleOne: ModuleOne {
    func one() -> Effect<Int, Never, NoRequirements> { .succeed(1) }
}

struct LiveModuleTwo: ModuleTwo {
    let base: Int

    func two() -> Effect<Int, Never, NoRequirements> { .succeed(base + 1) }
}

struct LiveModuleThree: ModuleThree {
    func three() -> Effect<Int, Never, NoRequirements> { .succeed(3) }
}

/// A scoped effect that records the acquisition of `name`, succeeds with `service`, and
/// records the release of `name` when the scope closes.
func recorded<Service: Sendable>(
    _ name: String,
    _ service: Service,
    in log: Log
) -> ScopedEffect<Service, Never, NoRequirements> {
    Effect.acquireRelease(acquire: log.record("Acquiring \(name)").as(service)) { _, _ in
        log.record("Releasing \(name)")
    }
}

func makeLayer1(_ log: Log) -> Layer<any ProvidesModuleOne, Never, NoRequirements> {
    LiveModuleOne.layer(recorded("Module 1", LiveModuleOne(), in: log))
}

func makeLayer2(_ log: Log) -> Layer<any ProvidesModuleTwo, Never, NoRequirements> {
    LiveModuleTwo.layer(recorded("Module 2", LiveModuleTwo(base: 1), in: log))
}

func makeLayer3(_ log: Log) -> Layer<any ProvidesModuleThree, Never, NoRequirements> {
    LiveModuleThree.layer(recorded("Module 3", LiveModuleThree(), in: log))
}

/// A layer of `ModuleTwo` that needs `ModuleOne`: its `two()` adds one to `one()`.
func makeDependentLayer2(_ log: Log) -> Layer<any ProvidesModuleTwo, Never, any ProvidesModuleOne> {
    LiveModuleTwo.layer(
        #scopedEffect {
            let one = #yield(#yield((any ModuleOne).self).one())
            return #yield(recorded("Module 2", LiveModuleTwo(base: one), in: log).widen { $0 })
        }
    )
}

/// An effect that reads `ModuleOne` and succeeds with its `one()`.
func readOne() -> Effect<Int, Never, any ProvidesModuleOne> {
    #effect { #yield(#yield((any ModuleOne).self).one()) }
}

/// An effect that reads `ModuleTwo` and succeeds with its `two()`.
func readTwo() -> Effect<Int, Never, any ProvidesModuleTwo> {
    #effect { #yield(#yield((any ModuleTwo).self).two()) }
}

@Layer
struct ModulesLayer: ProvidesModuleOne, ProvidesModuleTwo {}
