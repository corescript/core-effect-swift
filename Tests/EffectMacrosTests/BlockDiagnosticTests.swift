import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("Effect block diagnostics")
struct BlockDiagnosticTests {
    @Test("#yield in a nested closure or function is an error recommending Effect.forEach")
    func yieldInNestedClosure() {
        assertExpansion(
            #"""
            let program = #effect {
                let prices = items.map { #yield(price($0)) }
                func helper() -> Int { #yield(load()) }
                return prices
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    let prices = items.map { #yield(price($0)) }
                    func helper() -> Int { #yield(load()) }
                    return prices
                }
                """#,
            diagnostics: [
                diagnostic(.yieldInNestedClosure, line: 2, column: 30),
                diagnostic(.yieldInNestedClosure, line: 3, column: 28),
            ]
        )
    }

    @Test("Mutating a variable declared outside the block is an error recommending Ref")
    func outerVariableMutation() {
        assertExpansion(
            #"""
            var total = 0
            let program = #effect {
                total += #yield(price())
                swap(&total, &other)
                var local = 0
                local += 1
                self.count = 1
                return local
            }
            """#,
            expandsTo: #"""
                var total = 0
                let program = #effect {
                    total += #yield(price())
                    swap(&total, &other)
                    var local = 0
                    local += 1
                    self.count = 1
                    return local
                }
                """#,
            diagnostics: [
                diagnostic(.outerMutation("total"), line: 3, column: 5),
                diagnostic(.outerMutation("total"), line: 4, column: 11),
                diagnostic(.outerMutation("other"), line: 4, column: 19),
            ]
        )
    }

    @Test("A nested closure's parameters and locals, $0 included, are not outer variables")
    func closureParameterMutation() {
        assertExpansion(
            #"""
            let program = #effect {
                counter.withLock { $0 += 1 }
                counter.withLock { value in value += 1 }
                pairs.forEach { (key: inout String, count: inout Int) in
                    var seen = 0
                    seen += 1
                    count += seen
                }
                total += 1
                return #yield(price())
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    counter.withLock { $0 += 1 }
                    counter.withLock { value in value += 1 }
                    pairs.forEach { (key: inout String, count: inout Int) in
                        var seen = 0
                        seen += 1
                        count += seen
                    }
                    total += 1
                    return #yield(price())
                }
                """#,
            diagnostics: [diagnostic(.outerMutation("total"), line: 9, column: 5)]
        )
    }

    @Test("await, async let, and for await are errors recommending Effect.async")
    func awaitInBlock() {
        assertExpansion(
            #"""
            let program = #effect {
                let cart = await fetch()
                async let other = fetch()
                for await event in events {
                    print(event)
                }
                let task = Task { await fetch() }
                return cart
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    let cart = await fetch()
                    async let other = fetch()
                    for await event in events {
                        print(event)
                    }
                    let task = Task { await fetch() }
                    return cart
                }
                """#,
            diagnostics: [
                diagnostic(.awaitInBlock, line: 2, column: 16),
                diagnostic(.awaitInBlock, line: 3, column: 5),
                diagnostic(.awaitInBlock, line: 4, column: 9),
            ]
        )
    }

    @Test("try whose error would leave the block is an error recommending Effect.try")
    func tryInBlock() {
        assertExpansion(
            #"""
            let program = #effect {
                let a = try parse(text)
                let b = try? parse(text)
                do {
                    let c = try parse(text)
                    print(c)
                } catch {
                    print(error)
                }
                do {
                    _ = try parse(#yield(load()))
                } catch {
                    print(error)
                }
                return a
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    let a = try parse(text)
                    let b = try? parse(text)
                    do {
                        let c = try parse(text)
                        print(c)
                    } catch {
                        print(error)
                    }
                    do {
                        _ = try parse(#yield(load()))
                    } catch {
                        print(error)
                    }
                    return a
                }
                """#,
            diagnostics: [
                diagnostic(.tryInBlock, line: 2, column: 13),
                diagnostic(.tryInBlock, line: 11, column: 13),
            ]
        )
    }

    @Test("#yield that Swift would evaluate conditionally is an error")
    func conditionalYields() {
        assertExpansion(
            #"""
            let program = #effect {
                let a = flag && #yield(check())
                let b = cached ?? #yield(load())
                let c = flag ? #yield(load()) : 0
                let d = cart?.add(#yield(item()))
                let e = if flag { #yield(load()) } else { 0 }
                return a
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    let a = flag && #yield(check())
                    let b = cached ?? #yield(load())
                    let c = flag ? #yield(load()) : 0
                    let d = cart?.add(#yield(item()))
                    let e = if flag { #yield(load()) } else { 0 }
                    return a
                }
                """#,
            diagnostics: [
                diagnostic(.conditionalYield(after: "&&"), line: 2, column: 21),
                diagnostic(.conditionalYield(after: "??"), line: 3, column: 23),
                diagnostic(.conditionalYield(after: "?:"), line: 4, column: 20),
                diagnostic(.conditionalYield(after: "?."), line: 5, column: 23),
                diagnostic(.yieldInExpressionBranch, line: 6, column: 23),
            ]
        )
    }

    @Test("A call that would run after a later #yield in its statement is an error")
    func reorderedCall() {
        assertExpansion(
            #"""
            let program = #effect {
                let total = subtotal() + #yield(shipping())
                let fine = #yield(shipping()) + subtotal()
                return total + fine
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    let total = subtotal() + #yield(shipping())
                    let fine = #yield(shipping()) + subtotal()
                    return total + fine
                }
                """#,
            diagnostics: [
                diagnostic(.yieldReordersCall("subtotal(…)"), line: 2, column: 17)
            ]
        )
    }

    @Test("fallthrough, #if, and pattern var across #yield are errors with rewrites")
    func unsupportedConstructs() {
        assertExpansion(
            #"""
            let program = #effect {
                switch #yield(status()) {
                case .open:
                    fallthrough
                default:
                    break
                }
                #if DEBUG
                #yield(log("debug"))
                #endif
                if var cart = cached {
                    cart = #yield(refresh(cart))
                    print(cart)
                }
                return 0
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    switch #yield(status()) {
                    case .open:
                        fallthrough
                    default:
                        break
                    }
                    #if DEBUG
                    #yield(log("debug"))
                    #endif
                    if var cart = cached {
                        cart = #yield(refresh(cart))
                        print(cart)
                    }
                    return 0
                }
                """#,
            diagnostics: [
                diagnostic(.ifConfigInBlock, line: 8, column: 5),
                diagnostic(.patternVariableAcrossYield("cart"), line: 11, column: 12),
                diagnostic(.fallthroughInLoweredSwitch, line: 4, column: 9),
            ]
        )
    }

    @Test("break out of a switch from a region inside it is an error")
    func jumpAcrossRegion() {
        assertExpansion(
            #"""
            let program = #effect {
                switch mode {
                case .fast:
                    do {
                        if #yield(check()) { break }
                    } catch {
                        return 1
                    }
                default:
                    return 2
                }
                return 0
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    switch mode {
                    case .fast:
                        do {
                            if #yield(check()) { break }
                        } catch {
                            return 1
                        }
                    default:
                        return 2
                    }
                    return 0
                }
                """#,
            diagnostics: [
                diagnostic(.jumpAcrossScope("break"), line: 5, column: 34)
            ]
        )
    }

    @Test("A var with a pattern that cannot be boxed is an error")
    func unsupportedVariable() {
        assertExpansion(
            #"""
            let program = #effect {
                var (a, b) = pair
                a += #yield(load())
                return a + b
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    var (a, b) = pair
                    a += #yield(load())
                    return a + b
                }
                """#,
            diagnostics: [
                diagnostic(.unsupportedVariable, line: 2, column: 9)
            ]
        )
    }

    @Test("@EffectFn on a function inside a block is an error")
    func effectFnInBlock() {
        assertExpansion(
            #"""
            let program = #effect {
                @EffectFn
                func helper() -> Effect<Int, Never, NoRequirements> { 1 }
                return #yield(helper())
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    @EffectFn
                    func helper() -> Effect<Int, Never, NoRequirements> { 1 }
                    return #yield(helper())
                }
                """#,
            diagnostics: [
                diagnostic(.effectFnInBlock, line: 3, column: 10)
            ]
        )
    }

    @Test("A #yield in the guard of a case with several patterns is an error")
    func yieldInGuardOfSeveralPatterns() {
        assertExpansion(
            #"""
            let program = #effect {
                switch kind {
                case .a, .b where #yield(isOpen()):
                    return 1
                default:
                    return 0
                }
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    switch kind {
                    case .a, .b where #yield(isOpen()):
                        return 1
                    default:
                        return 0
                    }
                }
                """#,
            diagnostics: [diagnostic(.yieldInGuardOfSeveralPatterns, line: 3, column: 17)]
        )
    }

    @Test("A case pattern's var used after the #yield in its guard is an error")
    func patternVariableAcrossGuard() {
        assertExpansion(
            #"""
            let program = #effect {
                switch kind {
                case .a(var n) where #yield(isOpen(n)) && n > 0:
                    return 1
                case .b(var m) where #yield(isOpen(m)):
                    m += 1
                    return m
                default:
                    return 0
                }
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    switch kind {
                    case .a(var n) where #yield(isOpen(n)) && n > 0:
                        return 1
                    case .b(var m) where #yield(isOpen(m)):
                        m += 1
                        return m
                    default:
                        return 0
                    }
                }
                """#,
            diagnostics: [
                diagnostic(.patternVariableAcrossYield("n"), line: 3, column: 17),
                diagnostic(.patternVariableAcrossYield("m"), line: 5, column: 17),
            ]
        )
    }
}
