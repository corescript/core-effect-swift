import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("guard, if, and switch in effect blocks")
struct ConditionalLoweringTests {
    @Test("guard lowers its else body and lifts a #yield in its first condition")
    func guardWithYieldInCondition() {
        assertExpansion(
            #"""
            let program = #effect {
                guard let cart = #yield(find(id)) else {
                    #yield(log("missing"))
                    throw CartError.notFound
                }
                return cart
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(find(id)), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        guard let cart = __yield_0 else {
                            let __effect_1 = __scope.lift(__resolveYield(log("missing")), { $0 })
                            return __scope.bind(__effect_1) { _ in
                                return __scope.fail(CartError.notFound)
                            }
                        }
                        return __scope.succeed(cart)
                    }
                }
                """#
        )
    }

    @Test("A #yield in a later guard condition splits the guard")
    func guardSplitsAtLaterYield() {
        assertExpansion(
            #"""
            let program = #effect {
                guard let cart = cached, cart.id != #yield(blockedID()) else {
                    return nil
                }
                return cart
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    guard let cart = cached else {
                        return __scope.succeed(nil)
                    }
                    let __effect_0 = __scope.lift(__resolveYield(blockedID()), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        guard cart.id != __yield_0 else {
                            return __scope.succeed(nil)
                        }
                        return __scope.succeed(cart)
                    }
                }
                """#
        )
    }

    @Test("if/else as the last statement returns from each branch")
    func ifElseDirectReturns() {
        assertExpansion(
            #"""
            let program = #effect {
                if #yield(isMember()) {
                    return #yield(memberPrice())
                } else {
                    return 10
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(isMember()), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        if __yield_0 {
                            return __scope.lift(__resolveYield(memberPrice()), { $0 })
                        } else {
                            return __scope.succeed(10)
                        }
                    }
                }
                """#
        )
    }

    @Test("Statements after an if/else become a join continuation")
    func ifElseJoin() {
        assertExpansion(
            #"""
            let program = #effect {
                let price = #yield(basePrice())
                if price > 100 {
                    #yield(log("expensive"))
                } else {
                    print("cheap")
                }
                return price
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(basePrice()), { $0 })
                    return __scope.bind(__effect_0) { price in
                        let __join_0 = __scope.join {
                            return __scope.succeed(price)
                        }
                        if price > 100 {
                            let __effect_1 = __scope.lift(__resolveYield(log("expensive")), { $0 })
                            return __scope.bind(__effect_1) { _ in
                                return __join_0()
                            }
                        } else {
                            print("cheap")
                            return __join_0()
                        }
                    }
                }
                """#
        )
    }

    @Test("An if that always exits and has no else keeps the rest inline")
    func ifWithoutElseThatExits() {
        assertExpansion(
            #"""
            let program = #effect {
                let cart = #yield(find())
                if cart.isEmpty {
                    return 0
                }
                return #yield(total(cart))
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(find()), { $0 })
                    return __scope.bind(__effect_0) { cart in
                        if cart.isEmpty {
                            return __scope.succeed(0)
                        }
                        return __scope.lift(__resolveYield(total(cart)), { $0 })
                    }
                }
                """#
        )
    }

    @Test("A #yield in a later if condition nests the rest of the conditions")
    func ifConditionSplitsAtLaterYield() {
        assertExpansion(
            #"""
            let program = #effect {
                if let cart = cached, #yield(isValid(cart)) {
                    return cart
                } else if #yield(canLoad()) {
                    return #yield(load())
                }
                return empty
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __join_0 = __scope.join {
                        return __scope.succeed(empty)
                    }
                    let __else_1 = __scope.join {
                        let __effect_0 = __scope.lift(__resolveYield(canLoad()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            if __yield_0 {
                                return __scope.lift(__resolveYield(load()), { $0 })
                            } else {
                                return __join_0()
                            }
                        }
                    }
                    if let cart = cached {
                        let __effect_2 = __scope.lift(__resolveYield(isValid(cart)), { $0 })
                        return __scope.bind(__effect_2) { __yield_2 in
                            if __yield_2 {
                                return __scope.succeed(cart)
                            } else {
                                return __else_1()
                            }
                        }
                    } else {
                        return __else_1()
                    }
                }
                """#
        )
    }

    @Test("An if expression as the whole block returns its branches")
    func ifExpressionImplicitReturn() {
        assertExpansion(
            #"""
            let program = #effect {
                if flag { #yield(load()) } else { 0 }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    if flag {
                        return __scope.lift(__resolveYield(load()), { $0 })
                    } else {
                        return __scope.succeed(0)
                    }
                }
                """#
        )
    }

    @Test("switch joins after its cases and break continues after it")
    func switchJoin() {
        assertExpansion(
            #"""
            let program = #effect {
                var label = ""
                switch #yield(status()) {
                case .open:
                    label = #yield(describe())
                case .closed(let reason) where reason.isEmpty:
                    break
                case .closed:
                    return "closed"
                @unknown default:
                    label = "unknown"
                }
                return label
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __box_label = __FiberBox("")
                    let __effect_0 = __scope.lift(__resolveYield(status()), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        let __join_0 = __scope.join {
                            return __scope.succeed(__box_label.value)
                        }
                        switch __yield_0 {
                        case .open:
                            let __effect_1 = __scope.lift(__resolveYield(describe()), { $0 })
                            return __scope.bind(__effect_1) { __yield_1 in
                                __box_label.value = __yield_1
                                return __join_0()
                            }
                        case .closed(let reason) where reason.isEmpty:
                            return __join_0()
                        case .closed:
                            return __scope.succeed("closed")
                        @unknown default:
                            __box_label.value = "unknown"
                            return __join_0()
                        }
                    }
                }
                """#
        )
    }

    @Test("switch as the last statement returns from each case")
    func switchDirectReturns() {
        assertExpansion(
            #"""
            let program = #effect {
                switch #yield(status()) {
                case .open:
                    return 1
                default:
                    return #yield(fallback())
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __effect_0 = __scope.lift(__resolveYield(status()), { $0 })
                    return __scope.bind(__effect_0) { __yield_0 in
                        switch __yield_0 {
                        case .open:
                            return __scope.succeed(1)
                        default:
                            return __scope.lift(__resolveYield(fallback()), { $0 })
                        }
                    }
                }
                """#
        )
    }

    @Test("A #yield in a case guard runs when its pattern matches; a second switch has the rest")
    func yieldInCaseGuard() {
        assertExpansion(
            #"""
            let program = #effect {
                switch next() {
                case .b:
                    return 1
                case .a(let n) where n > 5:
                    return 2
                case .a(let n) where #yield(check(n)):
                    return n
                case .a(var n) where #yield(check(n + 1)):
                    return 0
                case .a:
                    return 3
                case .c:
                    return 4
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __subject_0 = next()
                    let __cases_1 = __scope.join {
                        let __cases_2 = __scope.join {
                            switch __subject_0 {
                            case .b:
                                fatalError("pattern '~=' answered differently when re-evaluated after a #yield guard")
                            case .a:
                                return __scope.succeed(3)
                            case .c:
                                return __scope.succeed(4)
                            }
                        }
                        switch __subject_0 {
                        case .b:
                            fatalError("pattern '~=' answered differently when re-evaluated after a #yield guard")
                        case .a(var n) where true:
                            let __effect_0 = __scope.lift(__resolveYield(check(n + 1)), { $0 })
                            return __scope.bind(__effect_0) { __yield_0 in
                                guard __yield_0 else {
                                    return __cases_2()
                                }
                                return __scope.succeed(0)
                            }
                        default:
                            return __cases_2()
                        }
                    }
                    switch __subject_0 {
                    case .b:
                        return __scope.succeed(1)
                    case .a(let n) where n > 5:
                        return __scope.succeed(2)
                    case .a(let n) where true:
                        let __effect_1 = __scope.lift(__resolveYield(check(n)), { $0 })
                        return __scope.bind(__effect_1) { __yield_1 in
                            guard __yield_1 else {
                                return __cases_1()
                            }
                            return __scope.succeed(n)
                        }
                    default:
                        return __cases_1()
                    }
                }
                """#
        )
    }

    @Test("A split switch reads its subject once, even a name, and traps if a pattern changes")
    func splitSwitchSubject() {
        assertExpansion(
            #"""
            let program = #effect {
                switch level {
                case limit:
                    return "at limit"
                case let n where #yield(isHigh(n)):
                    return "high"
                default:
                    return "low"
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __subject_0 = level
                    let __cases_1 = __scope.join {
                        switch __subject_0 {
                        case limit:
                            fatalError("pattern '~=' answered differently when re-evaluated after a #yield guard")
                        default:
                            return __scope.succeed("low")
                        }
                    }
                    switch __subject_0 {
                    case limit:
                        return __scope.succeed("at limit")
                    case let n where true:
                        let __effect_0 = __scope.lift(__resolveYield(isHigh(n)), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            guard __yield_0 else {
                                return __cases_1()
                            }
                            return __scope.succeed("high")
                        }
                    default:
                        return __cases_1()
                    }
                }
                """#
        )
    }
}
