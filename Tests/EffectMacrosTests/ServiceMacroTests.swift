import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("@Service")
struct ServiceMacroTests {
    @Test("@Service on a public protocol with an explicit ID")
    func protocolWithExplicitID() {
        assertExpansion(
            #"""
            @Service("shop/CartStore")
            public protocol CartStore: Sendable {
                func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
            }
            """#,
            expandsTo: #"""
                public protocol CartStore: Sendable {
                    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
                }

                public protocol ProvidesCartStore: Sendable {
                    var _witness_CartStore: ServiceWitness<CartStoreService> { get }
                }

                public enum CartStoreService: ServiceKey {
                    public typealias Service = any CartStore
                    public typealias Requirement = any ProvidesCartStore
                    public static let id = "shop/CartStore"
                }

                public func __resolveYield(_ type: (any CartStore).Type) -> Effect<any CartStore, Never, any ProvidesCartStore> {
                    __resolveYield(CartStoreService.self)
                }

                extension CartStore {
                    public func asLayer() -> Layer<any ProvidesCartStore, Never, NoRequirements> {
                        Layer.succeed(CartStoreService.self, self)
                    }
                    public static func layer<Failure: Error, Requirements>(
                        _ make: Effect<Self, Failure, Requirements>
                    ) -> Layer<any ProvidesCartStore, Failure, Requirements> {
                        Layer.effect(CartStoreService.self, make.map { $0 })
                    }
                    public static func layer<Failure: Error, Requirements>(
                        _ make: ScopedEffect<Self, Failure, Requirements>
                    ) -> Layer<any ProvidesCartStore, Failure, Requirements> {
                        Layer.effect(CartStoreService.self, make.map { $0 })
                    }
                }
                """#,
            macros: ["Service"]
        )
    }

    @Test("Bare @Service on a protocol derives Module::Name")
    func protocolWithDerivedID() {
        assertExpansion(
            #"""
            @Service
            protocol Logger: Sendable {
                func info(_ message: String) -> Effect<Void, Never, NoRequirements>
            }
            """#,
            expandsTo: #"""
                protocol Logger: Sendable {
                    func info(_ message: String) -> Effect<Void, Never, NoRequirements>
                }

                protocol ProvidesLogger: Sendable {
                    var _witness_Logger: ServiceWitness<LoggerService> { get }
                }

                enum LoggerService: ServiceKey {
                    typealias Service = any Logger
                    typealias Requirement = any ProvidesLogger
                    static let id = "Shop::Logger"
                }

                func __resolveYield(_ type: (any Logger).Type) -> Effect<any Logger, Never, any ProvidesLogger> {
                    __resolveYield(LoggerService.self)
                }

                extension Logger {
                    func asLayer() -> Layer<any ProvidesLogger, Never, NoRequirements> {
                        Layer.succeed(LoggerService.self, self)
                    }
                    static func layer<Failure: Error, Requirements>(
                        _ make: Effect<Self, Failure, Requirements>
                    ) -> Layer<any ProvidesLogger, Failure, Requirements> {
                        Layer.effect(LoggerService.self, make.map { $0 })
                    }
                    static func layer<Failure: Error, Requirements>(
                        _ make: ScopedEffect<Self, Failure, Requirements>
                    ) -> Layer<any ProvidesLogger, Failure, Requirements> {
                        Layer.effect(LoggerService.self, make.map { $0 })
                    }
                }
                """#,
            macros: ["Service"]
        )
    }

    @Test("Bare @Service on a struct makes it its own key")
    func structWithDerivedID() {
        assertExpansion(
            #"""
            @Service
            struct Config: Sendable {
                let limit: Int
            }
            """#,
            expandsTo: #"""
                struct Config: Sendable {
                    let limit: Int
                }

                protocol ProvidesConfig: Sendable {
                    var _witness_Config: ServiceWitness<ConfigService> { get }
                }

                typealias ConfigService = Config

                extension Config: ServiceKey {
                    typealias Service = Config
                    typealias Requirement = any ProvidesConfig
                    static let id = "Shop::Config"
                    func asLayer() -> Layer<any ProvidesConfig, Never, NoRequirements> {
                        Layer.succeed(Config.self, self)
                    }
                    static func layer<Failure: Error, Requirements>(
                        _ make: Effect<Config, Failure, Requirements>
                    ) -> Layer<any ProvidesConfig, Failure, Requirements> {
                        Layer.effect(Config.self, make)
                    }
                    static func layer<Failure: Error, Requirements>(
                        _ make: ScopedEffect<Config, Failure, Requirements>
                    ) -> Layer<any ProvidesConfig, Failure, Requirements> {
                        Layer.effect(Config.self, make)
                    }
                }
                """#,
            macros: ["Service"]
        )
    }

    @Test("@Service on a nested package struct qualifies its names")
    func nestedStructWithExplicitID() {
        assertExpansion(
            #"""
            enum Shop {
                @Service("shop/Settings")
                package struct Settings: Sendable {
                    let currency: String
                }
            }
            """#,
            expandsTo: #"""
                enum Shop {
                    package struct Settings: Sendable {
                        let currency: String
                    }

                    package protocol ProvidesSettings: Sendable {
                        var _witness_Settings: ServiceWitness<SettingsService> { get }
                    }

                    package typealias SettingsService = Settings
                }

                extension Shop.Settings: ServiceKey {
                    package typealias Service = Shop.Settings
                    package typealias Requirement = any Shop.ProvidesSettings
                    package static let id = "shop/Settings"
                    package func asLayer() -> Layer<any Shop.ProvidesSettings, Never, NoRequirements> {
                        Layer.succeed(Shop.Settings.self, self)
                    }
                    package static func layer<Failure: Error, Requirements>(
                        _ make: Effect<Shop.Settings, Failure, Requirements>
                    ) -> Layer<any Shop.ProvidesSettings, Failure, Requirements> {
                        Layer.effect(Shop.Settings.self, make)
                    }
                    package static func layer<Failure: Error, Requirements>(
                        _ make: ScopedEffect<Shop.Settings, Failure, Requirements>
                    ) -> Layer<any Shop.ProvidesSettings, Failure, Requirements> {
                        Layer.effect(Shop.Settings.self, make)
                    }
                }
                """#,
            macros: ["Service"]
        )
    }

    @Test("@Service requires a file-scope protocol or a non-generic struct")
    func diagnostics() {
        assertExpansion(
            #"""
            @Service
            class Cache {}
            @Service
            struct Box<Value>: Sendable {}
            enum Shop {
                @Service
                protocol Inner: Sendable {}
            }
            """#,
            expandsTo: #"""
                class Cache {}
                struct Box<Value>: Sendable {}
                enum Shop {
                    protocol Inner: Sendable {}
                }
                """#,
            diagnostics: [
                diagnostic(.serviceDeclaration, line: 1, column: 1),
                diagnostic(.genericService, line: 4, column: 8),
                diagnostic(.nestedServiceProtocol, line: 7, column: 14),
            ],
            macros: ["Service"]
        )
    }
}
