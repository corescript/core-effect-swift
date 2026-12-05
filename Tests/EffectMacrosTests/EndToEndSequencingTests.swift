import Effect
import Synchronization
import Testing

private struct CartController {
    let prefix: String
    let log: EventLog

    @EffectFn
    func describe(id: String) -> Effect<
        String, LoadCartError, any ProvidesCartStore & ProvidesCartLogger
    > {
        let cart = #yield(loadCart(id: id))
        return "\(prefix)\(cart.id)"
    }

    @EffectFn("controller.opened")
    func opened() -> ScopedEffect<Int, Never, NoRequirements> {
        #yield(Effect.addFinalizer(.sync { log.append("controller closed") }))
        return 7
    }
}

@EffectFn
private func pureAnswer() -> PureEffect<Int> {
    40 + 2
}

/// CS-0001 gate 3, second bullet: blocks compile against the real `Effect` module and run.
///
/// Sequential and nested `#yield`, `throw`, typed failures and requirements, `any Error`
/// widening, `@EffectFn`, and every kind of yieldable value.
@Suite("End to end: sequencing")
struct EndToEndSequencingTests {
    @Test("sequential #yield, guard and throw through the requirement channel")
    func sequentialYields() async throws {
        let log = EventLog()
        #expect(try await Effect.run(providedLoadCart(id: "42", log: log)) == Cart(id: "42"))
        #expect(log.entries == ["loading 42"])
        let missing = await Effect.runExit(providedLoadCart(id: "7", log: log))
        #expect(missing.cause?.firstError == .notFound(id: "7"))
        let offline = await Effect.runExit(providedLoadCart(id: "offline", log: log))
        #expect(offline.cause?.firstError == .store(.offline))
    }

    @Test("nested #yield runs innermost and leftmost first, each once per run")
    func nestedYieldOrder() async throws {
        let log = EventLog()
        let nested = #effect {
            let sum = #yield(log.step("outer", #yield(log.step("a", 1)) + #yield(log.step("b", 2))))
            _ = #yield(log.step("discarded", 0))
            #yield(log.step("statement", 0).asVoid)
            return sum
        }
        #expect(try await Effect.run(nested) == 3)
        #expect(log.entries == ["a", "b", "outer", "discarded", "statement"])
        _ = try await Effect.run(nested)
        #expect(log.entries.count == 10)
    }

    @Test("a single expression, an empty block and a named block")
    func blockShapes() async throws {
        let inline: Effect<Int, Never, NoRequirements> = #effect { 40 + 2 }
        let empty: Effect<Void, Never, NoRequirements> = #effect {}
        let named = #effect("answer") { #yield(Effect.succeed(1)) }
        #expect(try await Effect.run(inline) == 42)
        #expect(try await Effect.run(empty) == ())
        #expect(try await Effect.run(named) == 1)
    }

    @Test("@EffectFn bodies, bare and named, unscoped and scoped")
    func effectFn() async throws {
        let log = EventLog()
        let controller = CartController(prefix: "#", log: log)
        let described = #provide(
            Layer.succeed(CartStoreService.self, InMemoryCartStore(carts: ["42": Cart(id: "42")])),
            as: (any ProvidesCartStore).self,
            to: controller.describe(id: "42"),
            remaining: (any ProvidesCartLogger).self
        )
        let complete = #provideService(
            (any CartLogger).self,
            RecordingLogger(log: log),
            to: described
        )
        #expect(try await Effect.run(complete) == "#42")
        #expect(try await Effect.run(pureAnswer()) == 42)
        let scoped = #scoped { #yield(controller.opened()) + 1 }
        #expect(try await Effect.run(scoped) == 8)
        #expect(log.entries == ["loading 42", "controller closed"])
    }

    @Test("every kind of yieldable value")
    func yieldables() async throws {
        let settingsTag = ServiceTag(Shop.SettingsService.self)
        let yielded: Effect<String, Never, any Shop.ProvidesSettings & ProvidesCartConfig> = #effect
        {
            let exit = #yield(Exit<Int, Never>.success(1))
            let config = #yield(CartConfig.self)
            let settings = #yield(Shop.Settings.self)
            let greeting = #yield(Greeting.self)
            let tagged = #yield(settingsTag)
            let count = #yield(Countdown(from: 3))
            return
                "\(exit) \(config.limit) \(settings.currency) \(greeting) \(tagged.currency) \(count)"
        }
        let configured = #provideService(
            CartConfig.self,
            CartConfig(limit: 3),
            to: yielded,
            remaining: (any Shop.ProvidesSettings).self
        )
        let provided = configured.providingService(
            Shop.SettingsService.self,
            Shop.Settings(currency: "EUR")
        )
        #expect(try await Effect.run(provided) == "1 3 EUR hello EUR 3")
        #expect(try await Effect.run(provided.locally(Greeting.self, "hi")) == "1 3 EUR hi EUR 3")
    }

    @Test("a block failing with any Error accepts every failure; a typed one accepts Never")
    func failureWidening() async throws {
        let log = EventLog()
        let widened: Effect<Int, any Error, NoRequirements> = #effect {
            let a = #yield(log.step("never", 1))
            let b = #yield(Effect<Int, StoreError, NoRequirements>.succeed(2))
            let c = #yield(Effect<Int, any Error, NoRequirements>.succeed(3))
            if a + b + c > 100 {
                throw StoreError.offline
            }
            return a + b + c
        }
        #expect(try await Effect.run(widened) == 6)
        let typed: Effect<Int, StoreError, NoRequirements> = #effect {
            let a = #yield(log.step("never", 1))
            let b = #yield(Effect<Int, StoreError, NoRequirements>.fail(.offline))
            return a + b
        }
        #expect(await Effect.runExit(typed).cause?.firstError == .offline)
        let failing: Effect<Int, any Error, NoRequirements> = #effect {
            _ = #yield(Effect<Int, StoreError, NoRequirements>.fail(.offline))
            return 0
        }
        await #expect(throws: StoreError.offline) { try await Effect.run(failing) }
    }

    @Test("a nested effect block keeps its own yields")
    func nestedBlocks() async throws {
        let log = EventLog()
        let outer = #effect {
            let inner = #effect { #yield(log.step("inner", 5)) * 2 }
            return #yield(inner) + 1
        }
        #expect(try await Effect.run(outer) == 11)
        #expect(log.entries == ["inner"])
    }

    @Test("a block returning #yield(Effect.never) runs until another fiber interrupts it")
    func returnsNever() async throws {
        let forever: Effect<Never, Never, NoRequirements> = #effect {
            return #yield(Effect.never)
        }
        let interrupted = #effect {
            let fiber = #yield(forever.forkChild())
            let exit = #yield(fiber.interrupt)
            return exit.cause?.hasInterruptsOnly == true
        }
        #expect(try await Effect.run(interrupted))
    }

    @Test("a closure in a block mutates its own parameters, $0 included")
    func closureParameters() async throws {
        let counter = Counter()
        let program: Effect<Int, Never, NoRequirements> = #effect {
            counter.value.withLock { $0 += 1 }
            let step = #yield(Effect.succeed(2))
            counter.value.withLock { value in value += step }
            return counter.value.withLock { $0 }
        }
        #expect(try await Effect.run(program) == 3)
        let scoped: Effect<Int, Never, NoRequirements> = Effect.scoped(
            #scopedEffect {
                counter.value.withLock { $0 *= 10 }
                return counter.value.withLock { $0 }
            }
        )
        #expect(try await Effect.run(scoped) == 30)
    }
}

private final class Counter: Sendable {
    let value = Mutex(0)
}
