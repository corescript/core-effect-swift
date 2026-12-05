import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("Effect blocks nested in effect blocks")
struct NestedBlockTests {
    @Test("A nested block takes the channels it does not name from the enclosing block")
    func channelsFromEnclosingBlock() {
        assertExpansion(
            #"""
            let program = #effect {
                let carts = #yield(Effect.forEach(ids) { id in
                    #effect { #yield(load(id)) }
                })
                let typed = #effect(failing: CartError.self) { #yield(check()) }
                return #yield(typed) + carts.count
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(Effect.forEach(ids) { id in
                                __nestedBlock(success: {
                                        __yieldPlaceholder(load(id))
                                    }, failing: __scope.failureType, requiring: __scope.requirementsType, Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 3) { __scope in
                                        return __scope.lift(__resolveYield(load(id)), { $0 })
                                    })
                            }), { $0 })
                    return __scope.bind(__effect_0) { carts in
                        let typed = __nestedBlock(success: {
                                __yieldPlaceholder(check())
                            }, failing: CartError.self, requiring: __scope.requirementsType, Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 5) { __scope in
                                return __scope.lift(__resolveYield(check()), { $0 })
                            })
                        let __effect_1 = __scope.lift(__resolveYield(typed), { $0 })
                        return __scope.bind(__effect_1) { __yield_1 in
                            return __scope.succeed(__yield_1 + carts.count)
                        }
                    }
                }
                """#
        )
    }

    @Test("A nested block names only its requirements and fails as the enclosing block does")
    func requirementsOnly() {
        assertExpansion(
            #"""
            let program = #effect(failing: CartError.self) {
                let limit = #yield(#effect(requiring: (any ProvidesConfig).self) {
                    #yield(Config.self).limit
                })
                return limit * 2
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(__nestedBlock(success: {
                                    __yieldPlaceholder(Config.self).limit
                                }, failing: __scope.failureType, requiring: (any ProvidesConfig).self, Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 2) { __scope in
                                    let __effect_0 = __scope.lift(__resolveYield(Config.self), { $0 })
                                    return __scope.bind(__effect_0) { __yield_0 in
                                        return __scope.succeed(__yield_0.limit)
                                    }
                                })), { $0 })
                    return __scope.bind(__effect_0) { limit in
                        return __scope.succeed(limit * 2)
                    }
                }
                """#
        )
    }

    @Test("A nested block naming both channels takes neither from the enclosing block")
    func bothChannels() {
        assertExpansion(
            #"""
            let program = #effect {
                let fiber = #yield(
                    #scopedEffect(failing: StoreError.self, requiring: NoRequirements.self) { [store] in
                        #yield(store.open())
                    }
                    .forkScoped()
                )
                return fiber
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(__nestedBlock(success: { [store] in
                                    __yieldPlaceholder(store.open())
                                }, failing: StoreError.self, requiring: NoRequirements.self, ScopedEffect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 3) { [store] __scope in
                                    return __scope.lift(__resolveYield(store.open()), { $0 })
                                })
                            .forkScoped()), { $0 })
                    return __scope.bind(__effect_0) { fiber in
                        return __scope.succeed(fiber)
                    }
                }
                """#
        )
    }

    @Test("Blocks nested in a nested block are placeholders in its success closure")
    func placeholders() {
        assertExpansion(
            #"""
            let program = #effect {
                #yield(#effect(failing: CartError.self) {
                    #yield(log("start"))
                    let total = #yield(#effect { #yield(count()) }) + #yield(#scoped(failing: CartError.self) { 1 })
                    let resource = #scopedEffect(requiring: (any ProvidesStore).self) { #yield(open()) }
                    _ = resource
                    return total
                })
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.lift(__resolveYield(__nestedBlock(success: {
                                    __yieldPlaceholder(log("start"))
                                    let total = __yieldPlaceholder(__blockPlaceholder {
                                            __yieldPlaceholder(count())
                                        }) + __yieldPlaceholder(__blockPlaceholder(failing: CartError.self) {
                                            1
                                        })
                                    let resource = __scopedBlockPlaceholder(requiring: (any ProvidesStore).self) {
                                        __yieldPlaceholder(open())
                                    }
                                    _ = resource
                                    return total
                                }, failing: CartError.self, requiring: __scope.requirementsType, Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 2) { __scope in
                                    let __effect_2 = __scope.lift(__resolveYield(log("start")), { $0 })
                                    return __scope.bind(__effect_2) { _ in
                                        let __effect_0 = __scope.lift(__resolveYield(__nestedBlock(success: {
                                                        __yieldPlaceholder(count())
                                                    }, failing: __scope.failureType, requiring: __scope.requirementsType, Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 4) { __scope in
                                                        return __scope.lift(__resolveYield(count()), { $0 })
                                                    })), { $0 })
                                        return __scope.bind(__effect_0) { __yield_0 in
                                            let __effect_1 = __scope.lift(__resolveYield(__nestedBlock(success: {
                                                            1
                                                        }, failing: CartError.self, requiring: __scope.requirementsType, Effect.__scopedGen(name: nil, fileID: "Shop/Cart.swift", line: 4) { __scope in
                                                            return __scope.succeed(1)
                                                        })), { $0 })
                                            return __scope.bind(__effect_1) { __yield_1 in
                                                let total = __yield_0 + __yield_1
                                                let resource = __nestedBlock(success: {
                                                        __yieldPlaceholder(open())
                                                    }, failing: __scope.failureType, requiring: (any ProvidesStore).self, ScopedEffect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 5) { __scope in
                                                        return __scope.lift(__resolveYield(open()), { $0 })
                                                    })
                                                _ = resource
                                                return __scope.succeed(total)
                                            }
                                        }
                                    }
                                })), { $0 })
                }
                """#
        )
    }
}
