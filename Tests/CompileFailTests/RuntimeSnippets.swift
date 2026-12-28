/// The Swift sources the layer and runtime compile-fail tests build beside ``Snippets/prelude``.
enum RuntimeSnippets {
    /// A named layer of the prelude's two protocol services, a logger to build it with, and a
    /// layer of `CartLogger` that needs `CartStore`.
    private static let declarations = """
        @Layer
        struct ShopLayer: ProvidesCartStore, ProvidesCartLogger {}

        struct SilentLogger: CartLogger {
            func info(_ message: String) -> Effect<Void, Never, NoRequirements> { .void }
        }

        func loggerNeedingStore() -> Layer<any ProvidesCartLogger, Never, any ProvidesCartStore> {
            SilentLogger.layer(Effect.service(CartStoreService.self).map { _ in SilentLogger() })
        }

        """

    /// A program that builds and runs layers correctly, so a failing snippet fails for its own
    /// reason.
    static let control =
        declarations + """
            func runtimeControl() async throws -> Cart {
                let layer = ShopLayer.make(InMemoryCartStore().asLayer(), SilentLogger().asLayer())
                let runtime = ManagedRuntime(layer: layer)
                let cart = try await runtime.run(loadCart(id: "1")) { $0 }
                let stores = ManagedRuntime(layer: InMemoryCartStore().asLayer())
                _ = try await stores.run(Effect.service(CartStoreService.self))
                let wired = loggerNeedingStore().providing(InMemoryCartStore().asLayer())
                let merged = #mergeLayers(
                    as: (any ProvidesCartStore & ProvidesCartLogger).self,
                    InMemoryCartStore().asLayer(),
                    wired
                )
                _ = loadCart(id: "1").providing(merged)
                await runtime.dispose()
                return cart
            }
            """

    static let runMissingService =
        declarations + """
            func runMissing() async throws -> Cart {
                let runtime = ManagedRuntime(layer: InMemoryCartStore().asLayer())
                return try await runtime.run(loadCart(id: "1"))
            }
            """

    static let runProofMissingService =
        declarations + """
            func runMissing() async throws -> Cart {
                let runtime = ManagedRuntime(layer: InMemoryCartStore().asLayer())
                return try await runtime.run(loadCart(id: "1")) { $0 }
            }
            """

    static let mergeMissingService =
        declarations + """
            let merged = #mergeLayers(
                as: (any ProvidesCartStore & ProvidesCartLogger).self,
                InMemoryCartStore().asLayer()
            )
            """

    static let layerWrongService =
        declarations + """
            let shop = ShopLayer.make(InMemoryCartStore().asLayer(), CartConfig(limit: 1).asLayer())
            """

    static let providingWrongLayer =
        declarations + """
            let program = loadCart(id: "1").providing(InMemoryCartStore().asLayer())
            """

    static let wiringWrongDependency =
        declarations + """
            let wired = loggerNeedingStore().providing(CartConfig(limit: 1).asLayer())
            """

    static let wiringProofWrongDependency =
        declarations + """
            let wired = loggerNeedingStore().providing(CartConfig(limit: 1).asLayer()) { $0 }
            """
}
