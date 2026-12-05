import Effect
import Testing

/// A block nested in another takes each channel it does not name, `failing:` or `requiring:`,
/// from the enclosing block, and its success type from its body, as the macro's declaration
/// infers them from context at the top level.
@Suite("End to end: nested blocks")
struct EndToEndNestedBlockTests {
    @Test("A nested block naming only its failure takes the enclosing requirements")
    func nestedFailureOnly() async throws {
        let program: Effect<String, LoadCartError, NoRequirements> =
            #effect(failing: LoadCartError.self) {
                let value = #yield(#effect(failing: LoadCartError.self) { return "ok" })
                return value
            }
        #expect(try await Effect.run(program) == "ok")
    }

    @Test("A nested block naming only its failure can yield the enclosing block's services")
    func nestedFailureOnlyWithServices() async throws {
        let program: Effect<Cart, LoadCartError, any ProvidesCartStore> =
            #effect(failing: LoadCartError.self) {
                return #yield(
                    #effect(failing: LoadCartError.self) {
                        let store = #yield((any CartStore).self)
                        let cart = #yield(store.find(id: "42").mapError(LoadCartError.store))
                        guard let cart else {
                            throw LoadCartError.notFound(id: "42")
                        }
                        return cart
                    }
                )
            }
        let store = InMemoryCartStore(carts: ["42": Cart(id: "42")])
        let provided = program.providingService(CartStoreService.self, store)
        #expect(try await Effect.run(provided) == Cart(id: "42"))
    }

    @Test("A nested block naming only its failure can be forked and joined")
    func nestedFailureOnlyForked() async throws {
        let program: Effect<String, LoadCartError, NoRequirements> =
            #effect(failing: LoadCartError.self) {
                let fiber = #yield(
                    #effect(failing: LoadCartError.self) {
                        throw LoadCartError.notFound(id: "7")
                    }
                    .forkChild()
                )
                let exit = #yield(fiber.awaitExit)
                return exit.isFailure ? "failed" : "succeeded"
            }
        #expect(try await Effect.run(program) == "failed")
    }

    @Test("A nested block naming only its requirements fails as the enclosing block does")
    func nestedRequirementsOnly() async throws {
        let program: Effect<Int, LoadCartError, any ProvidesCartConfig> =
            #effect(failing: LoadCartError.self) {
                let limit = #yield(
                    #effect(requiring: (any ProvidesCartConfig).self) {
                        let config = #yield(CartConfig.self)
                        guard config.limit > 0 else {
                            throw LoadCartError.notFound(id: "limit")
                        }
                        return config.limit
                    }
                )
                return limit * 2
            }
        let provided = program.providingService(CartConfig.self, CartConfig(limit: 21))
        #expect(try await Effect.run(provided) == 42)
    }

    @Test("A nested block naming neither channel takes both from the enclosing block")
    func nestedNeitherChannel() async throws {
        let program: Effect<Int, LoadCartError, any ProvidesCartConfig> =
            #effect(failing: LoadCartError.self) {
                let fiber = #yield(
                    #effect {
                        let config = #yield(CartConfig.self)
                        if config.limit == 0 {
                            throw LoadCartError.notFound(id: "limit")
                        }
                        return config.limit
                    }
                    .forkChild()
                )
                return #yield(fiber.join) + 1
            }
        let provided = program.providingService(CartConfig.self, CartConfig(limit: 41))
        #expect(try await Effect.run(provided) == 42)
    }

    @Test("A nested block used where another failure is expected names it")
    func nestedFinalizerNamesNever() async throws {
        let log = EventLog()
        let program: Effect<Int, LoadCartError, NoRequirements> =
            #effect(failing: LoadCartError.self) {
                let value = #yield(
                    log.step("work", 1)
                        .ensuring(#effect(failing: Never.self) { log.append("finalized") })
                )
                if value > 1 {
                    throw LoadCartError.notFound(id: "big")
                }
                return value
            }
        #expect(try await Effect.run(program) == 1)
        #expect(log.entries == ["work", "finalized"])
    }

    @Test("The testing guide's retry example runs, retrying with orElse instead of a schedule")
    func guideRetryExample() async throws {
        try await Effect.run(
            #effect(failing: TransientError.self) {
                let attempts = #yield(Ref.make(0))
                let fiber = #yield(
                    #effect(failing: TransientError.self) {
                        let attempt = #yield(attempts.updateAndGet { $0 + 1 })
                        if attempt < 3 {
                            throw TransientError()
                        }
                        return "ok"
                    }
                    .retrying(times: 2)
                    .forkChild()
                )
                let value = #yield(fiber.join)
                #expect(value == "ok")
                #expect(#yield(attempts.get) == 3)
            }
        )
    }
}

private struct TransientError: Error {}

extension Effect {
    /// The effect, run again after each failure at most `times` more times: the guide's
    /// `retry(.exponential(base:))` without the schedule's delays.
    fileprivate func retrying(times: Int) -> Effect {
        times == 0 ? self : orElse { self.retrying(times: times - 1) }
    }
}
