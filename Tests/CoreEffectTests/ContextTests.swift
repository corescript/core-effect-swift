import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Context.test.ts` where it applies to the
/// erased map, plus the effect-level provision of CS-0001 §6.
@Suite("Context")
struct ContextTests {
    @Test("keeps the source immutable across additions")
    func immutable() {
        let source = Context().adding("A", 1)
        let result = source.adding("B", 2)
        #expect(source.ids == ["A"])
        #expect(result.ids == ["A", "B"])
    }

    @Test("removes a service")
    func removing() {
        #expect(!Context().adding("A", 1).removing("A").contains("A"))
    }

    @Test("distinguishes an undefined service from an absent service")
    func optionalValue() {
        let context = Context().adding("Undefined", Int?.none as Any)
        #expect(context.contains("Undefined"))
        #expect(!context.contains("Missing"))
        #expect(context["Missing"] == nil)
    }

    @Test("merges with right bias")
    func merging() {
        let left = Context().adding("A", 1).adding("B", 2)
        let right = Context().adding("A", 3).adding("C", 4)
        let merged = left.merging(right)
        #expect(merged.ids == ["A", "B", "C"])
        #expect(merged["A"] as? Int == 3)
        #expect(Context.empty.merging(left).ids == left.ids)
        #expect(left.merging(.empty).ids == left.ids)
    }

    @Test("resolves reference defaults lazily and caches them")
    func referenceDefaults() {
        let calls = Ref(0)
        let reference = Reference("ContextTest/LazyRef") {
            calls.setSync((calls.getSync() as! Int) + 1)
            return Token()
        }
        #expect(calls.getSync() as? Int == 0)
        let first = Context()[reference] as? Token
        #expect(calls.getSync() as? Int == 1)
        #expect(Context()[reference] as? Token === first)
        #expect(calls.getSync() as? Int == 1)
        #expect(Context().adding(reference, "set")[reference] as? String == "set")
    }

    @Test("service succeeds with the provided value and dies when it is missing")
    func serviceAccess() async throws {
        let provided = Effect.service("Config").providingService("Config", "prod")
        #expect(try await value(provided, as: String.self) == "prod")
        let missing = await runExit(.service("Config"))
        #expect(
            missing.cause?.firstDefect as? MissingServiceDefect
                == MissingServiceDefect(id: "Config")
        )
    }

    @Test("optionalService succeeds with nil when the service is missing")
    func optionalService() async throws {
        #expect(try await value(Effect.optionalService("Config"), as: String?.self) == nil)
        let provided = Effect.optionalService("Config").providingService("Config", "prod")
        #expect(try await value(provided, as: String?.self) == "prod")
    }

    @Test("innermost provision wins and the outer one returns afterwards")
    func innermostWins() async throws {
        let effect = Effect.all([
            .service("Config"),
            Effect.service("Config").providingService("Config", "inner"),
            .service("Config"),
        ])
        .providingService("Config", "outer")
        let values = try await value(effect, as: [Any].self)
        #expect(values.compactMap { $0 as? String } == ["outer", "inner", "outer"])
    }

    @Test("the context is restored when the provided effect fails")
    func restoredOnFailure() async throws {
        let effect = Effect.fail("boom").providingService("Config", "inner")
            .catch { _ in .service("Config") }
            .providingService("Config", "outer")
        #expect(try await value(effect, as: String.self) == "outer")
    }

    @Test("reference reads the default, and locally overrides it for one effect")
    func references() async throws {
        let level = Reference("LogLevel") { "info" }
        let effect = Effect.all([
            Effect.reference(level).locally(level, "debug"), .reference(level),
        ])
        let values = try await value(effect, as: [Any].self)
        #expect(values.compactMap { $0 as? String } == ["debug", "info"])
    }

    @Test("providingContext and updateContext change the context for one effect")
    func providingContext() async throws {
        let effect = Effect.all([
            Effect.context.providingContext(Context().adding("A", 1)),
            Effect.context.updateContext { $0.adding("B", 2) },
            .context,
        ])
        let contexts = try await value(effect, as: [Any].self).compactMap { $0 as? Context }
        #expect(contexts.map(\.ids) == [["A"], ["B"], []])
    }

    @Test("forked fibers and runs start from the given context")
    func runContext() async throws {
        let context = Context().adding("Config", "root")
        let effect = Effect.service("Config").forkChild().flatMap(as: Fiber.self) { $0.join }
        let result = try await Effect.run(effect, context: context)
        #expect(result as? String == "root")
    }

    @Test("MaxOpsBeforeYield is read from the context")
    func maxOpsBeforeYield() async throws {
        let effect = forever(.void).forkChild().flatMap(as: Fiber.self) { fiber in
            Effect.yieldNow.andThen(fiber.interrupt)
        }
        let exit = try await value(effect.locally(References.maxOpsBeforeYield, 1), as: Exit.self)
        #expect(exit.hasInterrupts)
    }
}
