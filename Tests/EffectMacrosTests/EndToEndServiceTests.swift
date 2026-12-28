import Effect
import Testing

@Layer
private struct AppLayer: ProvidesCartStore, ProvidesCartLogger {}

private func scopedResource(_ name: String, _ log: EventLog) -> ScopedEffect<
    String, Never, NoRequirements
> {
    #scopedEffect {
        log.append("open \(name)")
        #yield(Effect.addFinalizer(.sync { log.append("close \(name)") }))
        return name
    }
}

/// A block that needs both services and fails with the store's error.
private func findFirstCart() -> Effect<
    String, StoreError, any ProvidesCartStore & ProvidesCartLogger
> {
    #effect {
        let store = #yield((any CartStore).self)
        let logger = #yield((any CartLogger).self)
        #yield(logger.info("finding"))
        let cart = #yield(store.find(id: "42"))
        return cart?.id ?? "none"
    }
}

@EffectFn
private func failingFunction() -> Effect<Int, StoreError, NoRequirements> {
    throw StoreError.offline
}

@EffectFn(span: .none)
private func untracedFunction() -> Effect<Int, StoreError, NoRequirements> {
    throw StoreError.offline
}

/// CS-0001 gate 3, second bullet, for services and layers: `@Service` protocols and structs,
/// `@Layer`, `#mergeLayers`, `#provide`, `#provideService`, scoped blocks, `Layer.widen` and
/// `Layer.widenFailure`, and span and location capture, compiled and run.
@Suite("End to end: services, layers and spans")
struct EndToEndServiceTests {
    private let carts = ["42": Cart(id: "42")]

    @Test("@Layer and #mergeLayers merge layers that #provide provides")
    func layersAndProvide() async throws {
        let log = EventLog()
        let storeLayer = InMemoryCartStore(carts: carts).asLayer()
        let loggerLayer = RecordingLogger.layer(Effect.succeed(RecordingLogger(log: log)))
        let appLayer = AppLayer.make(storeLayer, loggerLayer)
        let program: Effect<Cart, LoadCartError, NoRequirements> = #provide(
            appLayer,
            to: loadCart(id: "42")
        )
        #expect(try await Effect.run(program) == Cart(id: "42"))
        let merged = #mergeLayers(
            as: (any ProvidesCartStore & ProvidesCartLogger).self,
            storeLayer,
            loggerLayer
        )
        #expect(try await Effect.run(#provide(merged, to: loadCart(id: "42"))) == Cart(id: "42"))
        let viaProviding = loadCart(id: "42").providing(appLayer) { $0 }
        #expect(try await Effect.run(viaProviding) == Cart(id: "42"))
        #expect(log.entries == ["loading 42", "loading 42", "loading 42"])
    }

    @Test("#provide and #provideService leave the requirements listed in remaining:")
    func partialProvision() async throws {
        let log = EventLog()
        let storeLayer = InMemoryCartStore(carts: carts).asLayer()
        let needsLogger = #provide(
            storeLayer,
            as: (any ProvidesCartStore).self,
            to: loadCart(id: "42"),
            remaining: (any ProvidesCartLogger).self
        )
        let remaining: Effect<Cart, LoadCartError, any ProvidesCartLogger> = needsLogger
        let complete = #provide(RecordingLogger(log: log).asLayer(), to: remaining)
        #expect(try await Effect.run(complete) == Cart(id: "42"))
        let config = #provideService(
            CartConfig.self,
            CartConfig(limit: 9),
            to: #effect { #yield(CartConfig.self).limit }
                as Effect<Int, Never, any ProvidesCartConfig>
        )
        #expect(try await Effect.run(config) == 9)
        let configLayer = CartConfig(limit: 4).asLayer()
        let viaLayer = #provide(
            configLayer,
            to: #effect { #yield(CartConfig.self).limit }
                as Effect<Int, Never, any ProvidesCartConfig>
        )
        #expect(try await Effect.run(viaLayer) == 4)
    }

    @Test("widenFailure merges an infallible layer with a failing one")
    func widenFailureMerges() async throws {
        let log = EventLog()
        let failingStore = InMemoryCartStore.layer(
            Effect<InMemoryCartStore, StoreError, NoRequirements>.fail(.offline)
        )
        let loggerLayer = RecordingLogger(log: log).asLayer().widenFailure(to: StoreError.self)
        let named = AppLayer.make(failingStore, loggerLayer)
        let inline = #mergeLayers(
            as: (any ProvidesCartStore & ProvidesCartLogger).self,
            InMemoryCartStore(carts: carts).asLayer().widenFailure(),
            loggerLayer
        )
        let failed = await Effect.runExit(#provide(named, to: findFirstCart()))
        #expect(failed.cause?.firstError == .offline)
        #expect(try await Effect.run(#provide(inline, to: findFirstCart())) == "42")
        #expect(log.entries == ["finding"])
    }

    @Test("widen merges a layer that needs nothing with one that needs a service")
    func widenMerges() async throws {
        let log = EventLog()
        let configuredStore = InMemoryCartStore.layer(
            #effect {
                let config = #yield(CartConfig.self)
                return InMemoryCartStore(carts: config.limit > 0 ? ["42": Cart(id: "42")] : [:])
            } as Effect<InMemoryCartStore, Never, any ProvidesCartConfig>
        )
        let loggerLayer = RecordingLogger(log: log).asLayer()
        let merged = AppLayer.make(configuredStore, loggerLayer.widen { $0 })
        let needsConfig: Effect<Cart, LoadCartError, any ProvidesCartConfig> = #provide(
            merged,
            to: loadCart(id: "42")
        )
        let program = #provideService(CartConfig.self, CartConfig(limit: 1), to: needsConfig)
        #expect(try await Effect.run(program) == Cart(id: "42"))
    }

    @Test("a scoped Layer.effect releases its resource when the provided effect ends")
    func scopedLayer() async throws {
        let log = EventLog()
        let loggerLayer = RecordingLogger.layer(
            Effect.acquireRelease(acquire: .sync { log.append("acquire") }) { _, _ in
                .sync { log.append("release") }
            }
            .map { RecordingLogger(log: log) }
        )
        let program = #provide(
            loggerLayer,
            to: #effect { #yield(#yield((any CartLogger).self).info("use")) }
                as Effect<Void, Never, any ProvidesCartLogger>
        )
        try await Effect.run(program)
        #expect(log.entries == ["acquire", "use", "release"])
    }

    @Test("#scoped closes its scope in reverse order when the block ends")
    func scopedBlock() async throws {
        let log = EventLog()
        let resources: Effect<String, Never, NoRequirements> = #scoped {
            let a = #yield(scopedResource("a", log))
            let b = #yield(scopedResource("b", log))
            log.append("use")
            return a + b
        }
        #expect(try await Effect.run(resources) == "ab")
        #expect(log.entries == ["open a", "open b", "use", "close b", "close a"])
    }

    @Test("a named block and a bare @EffectFn annotate a failure with their span and location")
    func spans() async throws {
        let named: Effect<Int, StoreError, NoRequirements> = #effect("loadCart") {
            throw StoreError.offline
        }
        let report = try #require(await Effect.runExit(named).cause).formattedDescription()
        #expect(report.contains("at loadCart (EffectMacrosTests/EndToEndServiceTests.swift:"))
        let function = try #require(await Effect.runExit(failingFunction()).cause)
        #expect(function.formattedDescription().contains("EffectMacrosTests::failingFunction"))
        let unnamed: Effect<Int, StoreError, NoRequirements> = #effect { throw StoreError.offline }
        #expect(try #require(await Effect.runExit(unnamed).cause).annotations.isEmpty)
    }

    @Test("@EffectFn(span: .none) runs the function's effect in no span")
    func untracedSpan() async throws {
        let cause = try #require(await Effect.runExit(untracedFunction()).cause)
        #expect(cause.firstError == .offline)
        #expect(cause.annotations.isEmpty)
        #expect(!cause.formattedDescription().contains("untracedFunction"))
        let traced = try #require(await Effect.runExit(failingFunction()).cause)
        #expect(!traced.annotations.isEmpty)
    }
}
