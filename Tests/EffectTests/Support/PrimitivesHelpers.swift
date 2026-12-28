import Effect

/// Starts `effect` on a detached fiber that runs on the calling thread until it first suspends,
/// and returns the fiber.
func forkImmediately<Success: Sendable, Failure: Error>(
    _ effect: Effect<Success, Failure, NoRequirements>
) async throws -> Fiber<Success, Failure> {
    try await Effect.run(effect.forkDetached(options: ForkOptions(startsImmediately: true)))
}

/// The key of a test service: a step that effectful primitive operations read.
enum StepService: ServiceKey {
    typealias Service = Int
    typealias Requirement = any ProvidesStep
    static var id: String { "EffectTests.StepService" }
}

/// The requirement of an effect that reads ``StepService``.
protocol ProvidesStep: Sendable {
    // swift-format-ignore: AlwaysUseLowerCamelCase
    var _witness_Step: ServiceWitness<StepService> { get }
}

extension Effect where Success == Int, Failure == Never, Requirements == any ProvidesStep {
    /// An effect that succeeds with the step, and needs it.
    static var step: Effect { .service(StepService.self) }
}
