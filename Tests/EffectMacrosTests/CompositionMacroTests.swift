import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("#mergeLayers, #provide, and #provideService")
struct CompositionMacroTests {
    @Test("#mergeLayers maps each protocol in as: to the layer in the same position")
    func mergeLayers() {
        assertExpansion(
            #"""
            let appLayer = #mergeLayers(as: (any ProvidesCartStore & Shop.ProvidesSettings).self, storeLayer, settingsLayer)
            """#,
            expandsTo: #"""
                let appLayer = {
                    struct __MergedLayer: ProvidesCartStore, Shop.ProvidesSettings {
                        let _witness_CartStore: ServiceWitness<CartStoreService>
                        let _witness_Settings: ServiceWitness<Shop.SettingsService>
                    }
                    return Layer.__merge(storeLayer, settingsLayer) { (__layer0, __layer1) -> (any ProvidesCartStore & Shop.ProvidesSettings) in
                        __MergedLayer(_witness_CartStore: __layer0._witness_CartStore, _witness_Settings: __layer1._witness_Settings)
                    }
                }()
                """#
        )
    }

    @Test(
        "#provideService builds the requirements from the provided witness and the remaining ones"
    )
    func provideServiceWithRemaining() {
        assertExpansion(
            #"""
            let program = #provideService(CartStore.self, SQLiteCartStore(), to: loadCart(id: "42"), remaining: (any ProvidesLogger).self)
            """#,
            expandsTo: #"""
                let program = {
                    struct __ProvidedRequirements: ProvidesCartStore, ProvidesLogger {
                        let _witness_CartStore: ServiceWitness<CartStoreService>
                        let _witness_Logger: ServiceWitness<LoggerService>
                    }
                    return Effect.__provideService(CartStoreService.self, SQLiteCartStore(), to: loadCart(id: "42")) { (witness: ServiceWitness<CartStoreService>, remaining: (any ProvidesLogger)) in
                        __ProvidedRequirements(_witness_CartStore: witness, _witness_Logger: remaining._witness_Logger)
                    }
                }()
                """#
        )
    }

    @Test("#provideService without remaining: leaves no requirements")
    func provideServiceFully() {
        assertExpansion(
            #"""
            let program = #provideService((any CartStore).self, store, to: loadCart(id: "42"))
            let config = #provideService(Config.self, Config(limit: 3), to: limit)
            """#,
            expandsTo: #"""
                let program = {
                    struct __ProvidedRequirements: ProvidesCartStore {
                        let _witness_CartStore: ServiceWitness<CartStoreService>
                    }
                    return Effect.__provideService(CartStoreService.self, store, to: loadCart(id: "42")) { (witness: ServiceWitness<CartStoreService>, remaining: NoRequirements) in
                        __ProvidedRequirements(_witness_CartStore: witness)
                    }
                }()
                let config = {
                    struct __ProvidedRequirements: ProvidesConfig {
                        let _witness_Config: ServiceWitness<ConfigService>
                    }
                    return Effect.__provideService(ConfigService.self, Config(limit: 3), to: limit) { (witness: ServiceWitness<ConfigService>, remaining: NoRequirements) in
                        __ProvidedRequirements(_witness_Config: witness)
                    }
                }()
                """#
        )
    }

    @Test("#provide provides a whole layer, or the services in as: leaving those in remaining:")
    func provideLayer() {
        assertExpansion(
            #"""
            let complete = #provide(appLayer, to: program)
            let partial = #provide(storeLayer, as: (any ProvidesCartStore).self, to: program, remaining: (any ProvidesLogger).self)
            let only = #provide(storeLayer, as: (any ProvidesCartStore).self, to: program)
            """#,
            expandsTo: #"""
                let complete = Effect.__provide(appLayer, to: program) { $0 }
                let partial = {
                    struct __ProvidedRequirements: ProvidesCartStore, ProvidesLogger {
                        let _witness_CartStore: ServiceWitness<CartStoreService>
                        let _witness_Logger: ServiceWitness<LoggerService>
                    }
                    return Effect.__provide(storeLayer, to: program, input: { $0 }) { (provided, remaining: (any ProvidesLogger)) in
                        __ProvidedRequirements(_witness_CartStore: provided._witness_CartStore, _witness_Logger: remaining._witness_Logger)
                    }
                }()
                let only = {
                    struct __ProvidedRequirements: ProvidesCartStore {
                        let _witness_CartStore: ServiceWitness<CartStoreService>
                    }
                    return Effect.__provide(storeLayer, to: program, input: { $0 }) { (provided, remaining: NoRequirements) in
                        __ProvidedRequirements(_witness_CartStore: provided._witness_CartStore)
                    }
                }()
                """#
        )
    }

    @Test("Composition macros report layer counts, compositions, and duplicates")
    func diagnostics() {
        assertExpansion(
            #"""
            let a = #mergeLayers(as: (any ProvidesCartStore & ProvidesLogger).self, storeLayer)
            let b = #mergeLayers(as: AppServices.self, storeLayer)
            let c = #mergeLayers(as: (any ProvidesLogger & ProvidesLogger).self, x, y)
            let d = #provide(storeLayer, to: program, remaining: (any ProvidesLogger).self)
            let e = #provideService(makeKey(), store, to: program)
            let f = #provideService(CartStore.self, store, to: program, remaining: Logger.self)
            let g = #provideService(CartStore.self, store, to: program, remaining: (any ProvidesCartStore).self)
            """#,
            expandsTo: #"""
                let a = #mergeLayers(as: (any ProvidesCartStore & ProvidesLogger).self, storeLayer)
                let b = #mergeLayers(as: AppServices.self, storeLayer)
                let c = #mergeLayers(as: (any ProvidesLogger & ProvidesLogger).self, x, y)
                let d = #provide(storeLayer, to: program, remaining: (any ProvidesLogger).self)
                let e = #provideService(makeKey(), store, to: program)
                let f = #provideService(CartStore.self, store, to: program, remaining: Logger.self)
                let g = #provideService(CartStore.self, store, to: program, remaining: (any ProvidesCartStore).self)
                """#,
            diagnostics: [
                diagnostic(.layerCount(expected: 2, found: 1), line: 1, column: 9),
                diagnostic(.mergedComposition, line: 2, column: 22),
                diagnostic(.duplicateService("Logger"), line: 3, column: 26),
                diagnostic(.provideNeedsServices, line: 4, column: 43),
                diagnostic(.serviceType, line: 5, column: 25),
                diagnostic(.remainingComposition, line: 6, column: 61),
                diagnostic(.duplicateService("CartStore"), line: 7, column: 9),
            ]
        )
    }

    @Test("The macros declaring a local type report a generic context, which Swift rejects")
    func genericContext() {
        assertExpansion(
            #"""
            func assemble<Value>(_ value: Value) -> Layer<any ProvidesLogger, Never, NoRequirements> {
                #mergeLayers(as: (any ProvidesLogger).self, loggerLayer)
            }
            struct Holder<Value> {
                func run() -> Effect<Int, Never, NoRequirements> {
                    #provideService(Logger.self, logger, to: program)
                }
            }
            func plain() -> Effect<Int, Never, NoRequirements> {
                #provide(appLayer, to: program)
            }
            """#,
            expandsTo: #"""
                func assemble<Value>(_ value: Value) -> Layer<any ProvidesLogger, Never, NoRequirements> {
                    #mergeLayers(as: (any ProvidesLogger).self, loggerLayer)
                }
                struct Holder<Value> {
                    func run() -> Effect<Int, Never, NoRequirements> {
                        #provideService(Logger.self, logger, to: program)
                    }
                }
                func plain() -> Effect<Int, Never, NoRequirements> {
                    Effect.__provide(appLayer, to: program) { $0 }
                }
                """#,
            diagnostics: [
                diagnostic(.genericContext("mergeLayers"), line: 2, column: 5),
                diagnostic(.genericContext("provideService"), line: 6, column: 9),
            ]
        )
    }
}
