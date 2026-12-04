import CoreEffect
import Testing

/// `Effect.providing(_:local:)` and the layer constructors: Effect 4.1.7
/// `packages/effect/test/Effect.test.ts`, describe "provide", plus the CS-0001 gate 1 runtime
/// behavior of layers (diamond sharing, nested provision, `local` isolation).
@Suite("Layer provision", .timeLimit(.minutes(1)))
struct LayerProvideTests {
    typealias Fixtures = LayerFixtures

    @Test("subsequent calls share MemoMap")
    func subsequentCallsShareTheMemoMap() async throws {
        let builds = Fixtures.Counter()
        let layer = Layer.sync("MyNumber") {
            builds.increment()
            return 42
        }
        _ = try await run(
            Effect.void.providing(layer, local: true).providing(layer).providing(layer)
        )
        #expect(builds.value == 2)
    }

    @Test("a nested provision reuses the instance its enclosing provision built")
    func nestedProvisionReusesTheInstance() async throws {
        let layer = Layer.sync("Service") { Token() }
        let services = try await value(
            Effect.service("Service")
                .flatMap { outer in
                    let outer = Box(outer)
                    return Effect.service("Service").providing(layer).map { [outer.value, $0] }
                }
                .providing(layer),
            as: [Any].self
        )
        #expect(services.count == 2)
        #expect(services.first as? Token === services.last as? Token)
    }

    @Test("a local provision builds its own instance")
    func localProvisionIsIsolated() async throws {
        let layer = Layer.sync("Service") { Token() }
        let services = try await value(
            Effect.service("Service")
                .flatMap { outer in
                    let outer = Box(outer)
                    return Effect.service("Service").providing(layer, local: true)
                        .map { [outer.value, $0] }
                }
                .providing(layer),
            as: [Any].self
        )
        #expect(services.count == 2)
        #expect(services.first as? Token !== services.last as? Token)
    }

    @Test("shares a dependency across a diamond")
    func diamondSharesItsBase() async throws {
        let log = Log()
        let base = Fixtures.module(1, log)
        let left = Fixtures.module(2, log).providing(base)
        let right = Fixtures.module(3, log).providing(base)
        _ = try await run(Effect.void.providing(.merge([left, right])))
        let entries = log.entries
        #expect(entries.filter { $0 == Fixtures.acquiring(1) }.count == 1)
        #expect(entries.first == Fixtures.acquiring(1))
        #expect(entries.last == Fixtures.releasing(1))
        #expect(entries.count == 6)
    }

    @Test("provides the layer's services and releases its resources after the effect")
    func providesThenReleases() async throws {
        let log = Log()
        let effect = log.record("use").andThen(.service("Service1"))
        let service = try await value(effect.providing(Fixtures.module(1, log)), as: Int.self)
        #expect(service == 1)
        #expect(log.entries == [Fixtures.acquiring(1), "use", Fixtures.releasing(1)])
    }

    @Test("a build failure fails the effect without running it")
    func buildFailureSkipsTheEffect() async throws {
        let log = Log()
        let exit = await runExit(log.record("body").providing(.discarding(.fail("down"))))
        #expect(exit.cause?.firstError as? String == "down")
        #expect(log.entries.isEmpty)
    }

    @Test("the constructors provide their services")
    func constructorsProvideServices() async throws {
        let layer = Layer.merge([
            .succeed("A", 1),
            .sync("B") { 2 },
            .effect("C", .succeed(3)),
            .context(Context().adding("D", 4)),
            .discarding(.void),
            .empty,
        ])
        let services = try await value(
            Effect.all(["A", "B", "C", "D"].map(Effect.service)).providing(layer),
            as: [Any].self
        )
        #expect(services.compactMap { $0 as? Int } == [1, 2, 3, 4])
    }

    @Test("providingMerge provides the services of both layers")
    func providingMergeKeepsTheDependency() async throws {
        let layer = Layer.effect("Outer", Effect.service("Inner").map { "\($0)+outer" })
            .providingMerge(.succeed("Inner", "inner"))
        let services = try await value(
            Effect.all([.service("Inner"), .service("Outer")]).providing(layer),
            as: [Any].self
        )
        #expect(services.compactMap { $0 as? String } == ["inner", "inner+outer"])
    }

    @Test("providing outputs only the outer layer's services")
    func providingHidesTheDependency() async throws {
        let layer = Layer.effect("Outer", .service("Inner")).providing(.succeed("Inner", 1))
        let exit = await runExit(Effect.service("Inner").providing(layer))
        #expect(
            exit.cause?.firstDefect as? MissingServiceDefect == MissingServiceDefect(id: "Inner")
        )
    }

    @Test("flatMap builds the layer its function returns from the first layer's services")
    func flatMapChoosesTheNextLayer() async throws {
        let layer = Layer.succeed("Mode", "b").flatMap { context in
            .succeed("Chosen", "\(context["Mode"] ?? "none")-layer")
        }
        let chosen = try await value(Effect.service("Chosen").providing(layer), as: String.self)
        #expect(chosen == "b-layer")
    }
}
