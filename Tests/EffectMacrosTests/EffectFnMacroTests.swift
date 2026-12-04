import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("@EffectFn")
struct EffectFnMacroTests {
    @Test("Bare @EffectFn names the effect Module::function")
    func bareNameAtFileScope() {
        assertExpansion(
            #"""
            @EffectFn
            func loadCart(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore> {
                let store = #yield(CartStore.self)
                return #yield(store.find(id: id))
            }
            """#,
            expandsTo: #"""
                func loadCart(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore> {
                    return #effect("Shop::loadCart", fileID: "Shop/Cart.swift", line: 2) {
                        let store = #yield(CartStore.self)
                        return #yield(store.find(id: id))
                    }
                }
                """#,
            macros: ["EffectFn"]
        )
    }

    @Test("Bare @EffectFn names the effect after its enclosing types")
    func bareNameInTypes() {
        assertExpansion(
            #"""
            enum Shop {
                struct CartController {
                    @EffectFn
                    func refresh() -> Effect<Void, Never, NoRequirements> {
                        print("refreshing")
                    }
                }
            }
            extension Shop.CartController {
                @EffectFn
                func reload() -> PureEffect<Int> { 1 }
            }
            """#,
            expandsTo: #"""
                enum Shop {
                    struct CartController {
                        func refresh() -> Effect<Void, Never, NoRequirements> {
                            return #effect("Shop::Shop.CartController.refresh", fileID: "Shop/Cart.swift", line: 4) {
                                print("refreshing")
                            }
                        }
                    }
                }
                extension Shop.CartController {
                    func reload() -> PureEffect<Int> {
                        return #effect("Shop::Shop.CartController.reload", fileID: "Shop/Cart.swift", line: 11) {
                            1
                        }
                    }
                }
                """#,
            macros: ["EffectFn"]
        )
    }

    @Test("@EffectFn(\"name\") overrides the derived name")
    func explicitName() {
        assertExpansion(
            #"""
            @EffectFn("cart.load")
            func loadCart() -> IOEffect<Cart, LoadCartError> {
                #yield(find())
            }
            """#,
            expandsTo: #"""
                func loadCart() -> IOEffect<Cart, LoadCartError> {
                    return #effect("cart.load", fileID: "Shop/Cart.swift", line: 2) {
                        #yield(find())
                    }
                }
                """#,
            macros: ["EffectFn"]
        )
    }

    @Test("@EffectFn(span: .none) makes an unnamed block that runs in no span")
    func noSpan() {
        assertExpansion(
            #"""
            @EffectFn(span: .none)
            func loadCart() -> IOEffect<Cart, LoadCartError> {
                #yield(find())
            }
            """#,
            expandsTo: #"""
                func loadCart() -> IOEffect<Cart, LoadCartError> {
                    return #effect {
                        #yield(find())
                    }
                }
                """#,
            macros: ["EffectFn"]
        )
    }

    @Test("A function returning ScopedEffect becomes a #scopedEffect block")
    func scopedEffectReturn() {
        assertExpansion(
            #"""
            @EffectFn
            func openCart() -> ScopedEffect<Cart, Never, NoRequirements> {
                #yield(acquireCart())
            }
            """#,
            expandsTo: #"""
                func openCart() -> ScopedEffect<Cart, Never, NoRequirements> {
                    return #scopedEffect("Shop::openCart", fileID: "Shop/Cart.swift", line: 2) {
                        #yield(acquireCart())
                    }
                }
                """#,
            macros: ["EffectFn"]
        )
    }

    @Test("The #effect an @EffectFn body becomes lowers in turn")
    func fullExpansion() {
        assertExpansion(
            #"""
            @EffectFn
            func total() -> Effect<Int, Never, NoRequirements> {
                let price = #yield(price())
                return price * 2
            }
            """#,
            expandsTo: #"""
                func total() -> Effect<Int, Never, NoRequirements> {
                    return Effect.__gen(name: "Shop::total", fileID: "Shop/Cart.swift", line: 2) { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(price()), { $0 })
                        return __scope.bind(__effect_0) { price in
                            return __scope.succeed(price * 2)
                        }
                    }
                }
                """#
        )
    }

    @Test("@EffectFn requires a function returning an Effect or ScopedEffect, with a body")
    func diagnostics() {
        assertExpansion(
            #"""
            @EffectFn
            func count() -> Int {
                1
            }
            @EffectFn
            var count: Effect<Int, Never, NoRequirements> { #effect { 1 } }
            protocol Loader {
                @EffectFn
                func load() -> Effect<Int, Never, NoRequirements>
            }
            """#,
            expandsTo: #"""
                func count() -> Int {
                    1
                }
                var count: Effect<Int, Never, NoRequirements> { #effect { 1 } }
                protocol Loader {
                    func load() -> Effect<Int, Never, NoRequirements>
                }
                """#,
            diagnostics: [
                diagnostic(.effectFnReturnType, line: 2, column: 14),
                diagnostic(.effectFnNotFunction, line: 5, column: 1),
                diagnostic(.effectFnWithoutBody, line: 8, column: 5),
            ],
            macros: ["EffectFn"]
        )
    }
}
