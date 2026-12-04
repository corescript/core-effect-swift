/// The Swift sources the compile-fail tests build.
enum Snippets {
    /// Declarations every snippet builds beside: two protocol services, a struct service, and
    /// effects that need them.
    static let prelude = """
        import Effect

        struct Cart: Sendable, Equatable {
            let id: String
        }

        enum StoreError: Error, Equatable {
            case offline
        }

        enum LoadCartError: Error, Equatable {
            case store(StoreError)
            case notFound(id: String)
        }

        @Service("shop/CartStore")
        protocol CartStore: Sendable {
            func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
        }

        @Service
        protocol CartLogger: Sendable {
            func info(_ message: String) -> Effect<Void, Never, NoRequirements>
        }

        @Service
        struct CartConfig: Sendable {
            let limit: Int
        }

        struct InMemoryCartStore: CartStore {
            func find(id: String) -> Effect<Cart?, StoreError, NoRequirements> {
                .succeed(nil)
            }
        }

        func loadCart(
            id: String
        ) -> Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesCartLogger> {
            #effect {
                let store = #yield((any CartStore).self)
                let logger = #yield((any CartLogger).self)
                #yield(logger.info("loading \\(id)"))
                let cart = #yield(store.find(id: id).mapError(LoadCartError.store))
                guard let cart else { throw LoadCartError.notFound(id: id) }
                return cart
            }
        }

        func scopedValue() -> ScopedEffect<Int, Never, NoRequirements> {
            Effect.acquireRelease(acquire: Effect.succeed(1)) { _, _ in .void }
        }

        """

    /// A program using the prelude correctly, so a failing snippet fails for its own reason.
    static let control = """
        func control() async throws -> Cart {
            let needsLogger = #provideService(
                (any CartStore).self,
                InMemoryCartStore(),
                to: loadCart(id: "1"),
                remaining: (any ProvidesCartLogger).self
            )
            let reordered: Effect<Cart, LoadCartError, any ProvidesCartLogger & ProvidesCartStore> =
                loadCart(id: "1")
            _ = reordered
            let scoped: Effect<Int, Never, NoRequirements> = #scoped { #yield(scopedValue()) }
            _ = scoped
            _ = needsLogger
            return try await Effect.run(Effect<Cart, Never, NoRequirements>.succeed(Cart(id: "1")))
        }

        func checkedOutControl(
            id: String
        ) -> Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesCartLogger> {
            #effect {
                let cart = #yield(
                    loadCart(id: id).ensuring(
                        #effect(failing: Never.self) {
                            print("released")
                        }
                    )
                )
                return cart
            }
        }
        """

    static let missingService = """
        func missing(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartLogger> {
            #effect {
                let store = #yield((any CartStore).self)
                let cart = #yield(store.find(id: id).mapError(LoadCartError.store))
                guard let cart else { throw LoadCartError.notFound(id: id) }
                return cart
            }
        }
        """

    static let yieldNonService = """
        func notAService() -> Effect<Cart, Never, NoRequirements> {
            #effect {
                let cart = #yield(Cart.self)
                return cart
            }
        }
        """

    static let unprovidedRun = """
        func run() async throws -> Cart {
            try await Effect.run(loadCart(id: "1"))
        }
        """

    static let scopedRun = """
        func runScoped() async throws -> Int {
            try await Effect.run(scopedValue())
        }
        """

    static let provideUncovered = """
        func needsConfig() -> Effect<Int, Never, any ProvidesCartStore & ProvidesCartConfig & ProvidesCartLogger> {
            #effect { #yield(CartConfig.self).limit }
        }

        let program = #provide(
            InMemoryCartStore().asLayer(),
            as: (any ProvidesCartStore).self,
            to: needsConfig(),
            remaining: (any ProvidesCartLogger).self
        )
        """

    static let provideServiceWrongService = """
        let program = #provideService(
            (any CartStore).self,
            CartConfig(limit: 1),
            to: loadCart(id: "1"),
            remaining: (any ProvidesCartLogger).self
        )
        """

    static let wrongFailureAtYield = """
        func wrongFailure(id: String) -> Effect<Cart?, LoadCartError, any ProvidesCartStore> {
            #effect {
                let store = #yield((any CartStore).self)
                return #yield(store.find(id: id))
            }
        }
        """

    static let wrongFailureAtThrow = """
        func wrongThrow() -> Effect<Int, LoadCartError, NoRequirements> {
            #effect {
                throw StoreError.offline
            }
        }
        """

    static let scopedInEffect = """
        func scopedInEffect() -> Effect<Int, Never, NoRequirements> {
            #effect {
                let value = #yield(scopedValue())
                return value
            }
        }
        """

    static let forgedWitness = """
        struct Forged: ProvidesCartStore {
            var _witness_CartStore: ServiceWitness<CartStoreService> { ServiceWitness() }
        }
        """

    static let unlistedRequirement = """
        func needsConfig() -> Effect<Int, Never, any ProvidesCartStore & ProvidesCartConfig & ProvidesCartLogger> {
            #effect { #yield(CartConfig.self).limit }
        }

        let program = #provideService(
            (any CartStore).self,
            InMemoryCartStore(),
            to: needsConfig(),
            remaining: (any ProvidesCartLogger).self
        )
        """

    static let layerMissingService = """
        @Layer
        struct AppLayer: ProvidesCartStore, ProvidesCartLogger {}

        let appLayer = AppLayer.make(InMemoryCartStore().asLayer())
        """

    static let mergeWrongLayer = """
        let merged = #mergeLayers(
            as: (any ProvidesCartStore & ProvidesCartLogger).self,
            InMemoryCartStore().asLayer(),
            CartConfig(limit: 1).asLayer()
        )
        """

    static let failingFinalizer = """
        func checkedOut(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesCartLogger> {
            #effect {
                let cart = #yield(
                    loadCart(id: id).ensuring(
                        #effect {
                            print("released")
                        }
                    )
                )
                return cart
            }
        }
        """
}
