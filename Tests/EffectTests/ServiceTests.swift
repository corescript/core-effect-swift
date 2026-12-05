import Effect
import Testing

@Service("tests/Greeter")
protocol Greeter: Sendable {
    func greet(_ name: String) -> Effect<String, Never, NoRequirements>
}

@Service
protocol Counter: Sendable {
    func next() -> Effect<Int, Never, NoRequirements>
}

@Service("tests/Limits")
struct Limits: Sendable {
    let maximum: Int
}

enum Prefix: ReferenceKey {
    static let id = "tests/Prefix"
    static let defaultValue = "Hello"
}

private struct PoliteGreeter: Greeter {
    func greet(_ name: String) -> Effect<String, Never, NoRequirements> {
        Effect.reference(Prefix.self).map { "\($0), \(name)" }
    }
}

private final class CountingCounter: Counter {
    private let count = Ref(0)

    func next() -> Effect<Int, Never, NoRequirements> {
        count.updateAndGet { $0 + 1 }
    }
}

/// Services, references and requirements (CS-0001 §6 and gate 1, "Context, Requirements, &
/// Layer"): the positive compile-time cases, which the compile-fail tests complement, and the
/// runtime behavior of services and references.
@Suite("Services, references and requirements")
struct ServiceTests {
    private func greeting() -> Effect<String, Never, any ProvidesGreeter & ProvidesCounter> {
        #effect {
            let greeter = #yield((any Greeter).self)
            let count = #yield(#yield((any Counter).self).next())
            return #yield(greeter.greet("#\(count)"))
        }
    }

    @Test("Context.Service")
    func providingServices() async throws {
        let needsCounter = #provideService(
            (any Greeter).self,
            PoliteGreeter(),
            to: greeting(),
            remaining: (any ProvidesCounter).self
        )
        let program = needsCounter.providingService(CounterService.self, CountingCounter())
        #expect(try await Effect.run(program) == "Hello, #1")
    }

    @Test("requirement compositions are order-independent and deduplicated")
    func compositionLattice() async throws {
        let reordered: Effect<String, Never, any ProvidesCounter & ProvidesGreeter> = greeting()
        let duplicated:
            Effect<String, Never, any ProvidesGreeter & ProvidesCounter & ProvidesGreeter> =
                reordered
        let widened: Effect<String, Never, any ProvidesGreeter & ProvidesCounter & ProvidesLimits> =
            duplicated.widen { $0 }
        let layer = #mergeLayers(
            as: (any ProvidesGreeter & ProvidesCounter & ProvidesLimits).self,
            PoliteGreeter().asLayer(),
            CountingCounter().asLayer(),
            Limits(maximum: 1).asLayer()
        )
        #expect(try await Effect.run(widened.providing(layer)) == "Hello, #1")
    }

    @Test("Service and Reference inheritance across forks, and locally scoping")
    func inheritanceAndLocally() async throws {
        let forked =
            #effect {
                let fiber = #yield(Effect.service(GreeterService.self).forkChild())
                let greeter = #yield(fiber.join)
                return #yield(greeter.greet("fork"))
            } as Effect<String, Never, any ProvidesGreeter>
        let program = forked.providingService(GreeterService.self, PoliteGreeter())
        #expect(try await Effect.run(program) == "Hello, fork")
        #expect(try await Effect.run(program.locally(Prefix.self, "Hi")) == "Hi, fork")
        let outside = Effect.reference(Prefix.self)
            .zip(Effect.reference(Prefix.self).providingReference(Prefix.self, "Inner"))
        #expect(try await Effect.run(outside) == ("Hello", "Inner"))
    }

    @Test("optionalService and a ServiceTag's use and useSync")
    func optionalServiceAndTags() async throws {
        #expect(try await Effect.run(Effect.optionalService(LimitsService.self)) == nil)
        let provided = Effect.optionalService(LimitsService.self)
            .widen { (_: any ProvidesLimits) in () }
            .providingService(LimitsService.self, Limits(maximum: 3))
        #expect(try await Effect.run(provided)?.maximum == 3)
        let tag = ServiceTag(LimitsService.self)
        let used = tag.use { limits in Effect.succeed(limits.maximum * 2) }
        let synced = tag.useSync(\.maximum)
        #expect(
            try await Effect.run(used.providingService(LimitsService.self, Limits(maximum: 4))) == 8
        )
        #expect(
            try await Effect.run(synced.providingService(LimitsService.self, Limits(maximum: 5)))
                == 5
        )
    }

    @Test("Effect.context and Context<Services> prove the services they hold")
    func context() async throws {
        let captured = Effect<Context<any ProvidesLimits>, Never, any ProvidesLimits>.context()
            .providingService(LimitsService.self, Limits(maximum: 6))
        let context = try await Effect.run(captured)
        #expect(context.service(for: LimitsService.self).maximum == 6)
        #expect(
            context.removing(LimitsService.self).optionalService(for: LimitsService.self) == nil
        )
        let made = Context.make(LimitsService.self, Limits(maximum: 7)).addingReference(
            Prefix.self,
            "Yo"
        )
        #expect(made.reference(for: Prefix.self) == "Yo")
        #expect(Context.empty.reference(for: Prefix.self) == "Hello")
        let read = Effect.service(LimitsService.self).map(\.maximum).providingContext(made)
        #expect(try await Effect.run(read) == 7)
    }

    @Test("a missing service reached through a trusted tag dies with a defect")
    func missingServiceDefect() async {
        let forged = ServiceTag<Limits, NoRequirements>("tests/Absent")
        let exit = await Effect.runExit(forged.useSync(\.maximum))
        #expect(exit.hasDefects)
    }
}
