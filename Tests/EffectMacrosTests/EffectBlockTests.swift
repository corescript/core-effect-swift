import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("Effect blocks lower to continuations over a typed scope")
struct EffectBlockTests {
    @Test("let, discarded, and statement #yield bind in order")
    func sequentialYields() {
        assertExpansion(
            #"""
            let program = #effect {
                let store = #yield(CartStore.self)
                _ = #yield(log("loading"))
                #yield(store.warm())
                return store
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.bind(__resolveYield(CartStore.self), { $0 }) { store in
                        return __scope.bind(__resolveYield(log("loading")), { $0 }) { _ in
                            return __scope.bind(__resolveYield(store.warm()), { $0 }) { _ in
                                return __scope.succeed(store)
                            }
                        }
                    }
                }
                """#
        )
    }

    @Test("Nested #yield runs innermost and leftmost first through temporaries")
    func nestedYieldsLeftToRight() {
        assertExpansion(
            #"""
            let program = #effect {
                let total = #yield(add(#yield(first()), #yield(second())))
                return total
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.bind(__resolveYield(first()), { $0 }) { __yield_0 in
                        return __scope.bind(__resolveYield(second()), { $0 }) { __yield_1 in
                            return __scope.bind(__resolveYield(add(__yield_0, __yield_1)), { $0 }) { total in
                                return __scope.succeed(total)
                            }
                        }
                    }
                }
                """#
        )
    }

    @Test("A single expression is the block's value")
    func implicitTrailingExpression() {
        assertExpansion(
            #"""
            let answer = #effect { 40 + 2 }
            let loaded = #effect { #yield(load()) }
            let nothing = #effect {}
            """#,
            expandsTo: #"""
                let answer = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.succeed(40 + 2)
                }
                let loaded = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 2) { __scope in
                    return __scope.bind(__resolveYield(load()), { $0 }) { __yield_0 in
                        return __scope.succeed(__yield_0)
                    }
                }
                let nothing = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 3) { __scope in
                    return __scope.succeed(())
                }
                """#
        )
    }

    @Test("return succeeds and throw fails through the scope")
    func returnAndThrow() {
        assertExpansion(
            #"""
            let program = #effect {
                let cart = #yield(find())
                if cart.isEmpty {
                    throw CartError.empty
                }
                return cart.total
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.bind(__resolveYield(find()), { $0 }) { cart in
                        if cart.isEmpty {
                            return __scope.fail(CartError.empty)
                        }
                        return __scope.succeed(cart.total)
                    }
                }
                """#
        )
    }

    @Test("The optional name and an explicit location are passed to __gen")
    func spanName() {
        assertExpansion(
            #"""
            let named = #effect("loadCart") { 1 }
            let located = #effect("loadCart", fileID: "Other/File.swift", line: 9) { 1 }
            let typed = #effect(failing: CartError.self, requiring: (any ProvidesCartStore).self) { 1 }
            """#,
            expandsTo: #"""
                let named = Effect.__gen(name: "loadCart", fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.succeed(1)
                }
                let located = Effect.__gen(name: "loadCart", fileID: "Other/File.swift", line: 9) { __scope in
                    return __scope.succeed(1)
                }
                let typed = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 3) { __scope in
                    return __scope.succeed(1)
                }
                """#
        )
    }

    @Test("#scoped and #scopedEffect build through their own entry points")
    func scopedBuilders() {
        assertExpansion(
            #"""
            let used = #scoped {
                let file = #yield(open("cart.json"))
                return file.size
            }
            let resource = #scopedEffect {
                #yield(acquire())
            }
            """#,
            expandsTo: #"""
                let used = Effect.__scopedGen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.bind(__resolveYield(open("cart.json")), { $0 }) { file in
                        return __scope.succeed(file.size)
                    }
                }
                let resource = ScopedEffect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 5) { __scope in
                    return __scope.bind(__resolveYield(acquire()), { $0 }) { __yield_0 in
                        return __scope.succeed(__yield_0)
                    }
                }
                """#
        )
    }

    @Test("Nested effect blocks are lowered in place, with failing and requiring as a coercion")
    func nestedBlocks() {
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
                    return __scope.bind(__resolveYield(Effect.forEach(ids) { id in
                                Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 3) { __scope in
                                    return __scope.bind(__resolveYield(load(id)), { $0 }) { __yield_0 in
                                        return __scope.succeed(__yield_0)
                                    }
                                }
                            }), { $0 }) { carts in
                        let typed = (Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 5) { __scope in
                                return __scope.bind(__resolveYield(check()), { $0 }) { __yield_0 in
                                    return __scope.succeed(__yield_0)
                                }
                            } as Effect<_, CartError, _>)
                        return __scope.bind(__resolveYield(typed), { $0 }) { __yield_1 in
                            return __scope.succeed(__yield_1 + carts.count)
                        }
                    }
                }
                """#
        )
    }

    @Test("The block's capture list moves to the __gen closure")
    func captureList() {
        assertExpansion(
            #"""
            let program = #effect { [weak self] in
                #yield(self?.refresh() ?? done)
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { [weak self] __scope in
                    return __scope.bind(__resolveYield(self?.refresh() ?? done), { $0 }) { __yield_0 in
                        return __scope.succeed(__yield_0)
                    }
                }
                """#
        )
    }

    @Test("Statements without effects stay as written")
    func unchangedStatements() {
        assertExpansion(
            #"""
            let program = #effect {
                var total = 0
                for item in items {
                    total += item.price
                }
                print(total)
                return total
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    var total = 0
                    for item in items {
                        total += item.price
                    }
                    print(total)
                    return __scope.succeed(total)
                }
                """#
        )
    }
}
