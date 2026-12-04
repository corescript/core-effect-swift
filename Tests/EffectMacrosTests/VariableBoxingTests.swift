import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("Variables used across #yield")
struct VariableBoxingTests {
    @Test("A var used across #yield lives in a fiber box")
    func varAcrossYield() {
        assertExpansion(
            #"""
            let program = #effect {
                var total = 0
                for item in items {
                    total += #yield(price(item))
                }
                return total
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __box_total = __FiberBox(0)
                    return __scope.forEach(items) { item, __scope in
                        let __effect_0 = __scope.lift(__resolveYield(price(item)), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            __box_total.value += __yield_0
                            return __scope.succeed(.continue)
                        }
                    } then: {
                        return __scope.succeed(__box_total.value)
                    }
                }
                """#
        )
    }

    @Test("A let initialized in branches that yield lives in a box too")
    func deferredInitialization() {
        assertExpansion(
            #"""
            let program = #effect {
                let price: Int
                if member {
                    price = #yield(memberPrice())
                } else {
                    price = 10
                }
                return price
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __box_price = __FiberBox<Int>()
                    let __join_0 = __scope.join {
                        return __scope.succeed(__box_price.value)
                    }
                    if member {
                        let __effect_0 = __scope.lift(__resolveYield(memberPrice()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            __box_price.value = __yield_0
                            return __join_0()
                        }
                    } else {
                        __box_price.value = 10
                        return __join_0()
                    }
                }
                """#
        )
    }

    @Test("Boxed variables are renamed only where they are not shadowed")
    func shadowing() {
        assertExpansion(
            #"""
            let program = #effect {
                var count = 0
                let counts = values.map { count in count * 2 }
                if let count = optional {
                    print(count)
                }
                count += #yield(next())
                let copy = { [count] in count }
                return count + counts.count + copy()
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __box_count = __FiberBox(0)
                    let counts = values.map { count in count * 2 }
                    if let count = optional {
                        print(count)
                    }
                    let __effect_0 = __scope.lift(__resolveYield(next()), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        __box_count.value += __yield_0
                        let copy = { [count = __box_count.value] in count }
                        return __scope.succeed(__box_count.value + counts.count + copy())
                    }
                }
                """#
        )
    }

    @Test("A var not used across a continuation stays a var")
    func unboxedVariables() {
        assertExpansion(
            #"""
            let program = #effect {
                var attempts = 0
                attempts += 1
                print(attempts)
                let result = #yield(load())
                return result
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    var attempts = 0
                    attempts += 1
                    print(attempts)
                    let __effect_0 = __scope.lift(__resolveYield(load()), { $0 })
                    return __scope.bind(__effect_0) { result in
                        return __scope.succeed(result)
                    }
                }
                """#
        )
    }
}
