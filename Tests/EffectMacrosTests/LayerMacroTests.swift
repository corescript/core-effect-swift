import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("@Layer")
struct LayerMacroTests {
    @Test("@Layer adds witnesses and a make builder taking one layer per service")
    func namedLayer() {
        assertExpansion(
            #"""
            @Layer
            public struct AppLayer: ProvidesCartStore, Shop.ProvidesSettings, Sendable {}
            """#,
            expandsTo: #"""
                public struct AppLayer: ProvidesCartStore, Shop.ProvidesSettings, Sendable {

                    public let _witness_CartStore: ServiceWitness<CartStoreService>

                    public let _witness_Settings: ServiceWitness<Shop.SettingsService>

                    private init(_witness_CartStore: ServiceWitness<CartStoreService>, _witness_Settings: ServiceWitness<Shop.SettingsService>) {
                        self._witness_CartStore = _witness_CartStore
                        self._witness_Settings = _witness_Settings
                    }

                    public static func make<Failure: Error, In>(
                        _ cartStore: Layer<any ProvidesCartStore, Failure, In>,
                        _ settings: Layer<any Shop.ProvidesSettings, Failure, In>
                    ) -> Layer<AppLayer, Failure, In> {
                        Layer.__merge(cartStore, settings) { cartStore, settings in
                            AppLayer(_witness_CartStore: cartStore._witness_CartStore, _witness_Settings: settings._witness_Settings)
                        }
                    }
                }
                """#,
            macros: ["Layer"]
        )
    }

    @Test("make names its parameters after the services")
    func parameterNames() {
        assertExpansion(
            #"""
            @Layer
            struct NetworkLayer: ProvidesHTTPClient, ProvidesURLSession, ProvidesDefault {}
            """#,
            expandsTo: #"""
                struct NetworkLayer: ProvidesHTTPClient, ProvidesURLSession, ProvidesDefault {

                    let _witness_HTTPClient: ServiceWitness<HTTPClientService>

                    let _witness_URLSession: ServiceWitness<URLSessionService>

                    let _witness_Default: ServiceWitness<DefaultService>

                    private init(_witness_HTTPClient: ServiceWitness<HTTPClientService>, _witness_URLSession: ServiceWitness<URLSessionService>, _witness_Default: ServiceWitness<DefaultService>) {
                        self._witness_HTTPClient = _witness_HTTPClient
                        self._witness_URLSession = _witness_URLSession
                        self._witness_Default = _witness_Default
                    }

                    static func make<Failure: Error, In>(
                        _ httpClient: Layer<any ProvidesHTTPClient, Failure, In>,
                        _ urlSession: Layer<any ProvidesURLSession, Failure, In>,
                        _ `default`: Layer<any ProvidesDefault, Failure, In>
                    ) -> Layer<NetworkLayer, Failure, In> {
                        Layer.__merge(httpClient, urlSession, `default`) { httpClient, urlSession, `default` in
                            NetworkLayer(_witness_HTTPClient: httpClient._witness_HTTPClient, _witness_URLSession: urlSession._witness_URLSession, _witness_Default: `default`._witness_Default)
                        }
                    }
                }
                """#,
            macros: ["Layer"]
        )
    }

    @Test("@Layer requires a struct conforming to Provides protocols, each once")
    func diagnostics() {
        assertExpansion(
            #"""
            @Layer
            enum NotAStruct: ProvidesLogger {}
            @Layer
            struct Empty: Sendable {}
            @Layer
            struct Twice: ProvidesLogger, ProvidesLogger {}
            @Layer
            struct Generic<Value>: ProvidesLogger {}
            """#,
            expandsTo: #"""
                enum NotAStruct: ProvidesLogger {}
                struct Empty: Sendable {}
                struct Twice: ProvidesLogger, ProvidesLogger {}
                struct Generic<Value>: ProvidesLogger {}
                """#,
            diagnostics: [
                diagnostic(.layerDeclaration, line: 1, column: 1),
                diagnostic(.layerWithoutServices, line: 4, column: 8),
                diagnostic(.duplicateService("Logger"), line: 6, column: 8),
                diagnostic(.genericLayer, line: 8, column: 8),
            ],
            macros: ["Layer"]
        )
    }
}
