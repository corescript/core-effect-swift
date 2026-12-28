import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("Loops in effect blocks")
struct LoopLoweringTests {
    @Test("for with #yield runs on forEach with continue, break, and return as control values")
    func forLoop() {
        assertExpansion(
            #"""
            let program = #effect {
                for item in items where item.isListed {
                    if item.isFree { continue }
                    if #yield(check(item)) { break }
                    if item.isLast { return item }
                }
                return nil
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.forEach(items) { item, __scope in
                        guard item.isListed else {
                            return __scope.succeed(.continue)
                        }
                        if item.isFree {
                            return __scope.succeed(.continue)
                        }
                        let __effect_0 = __scope.lift(__resolveYield(check(item)), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            if __yield_0 {
                                return __scope.succeed(.break)
                            }
                            if item.isLast {
                                return __scope.succeed(.return(item))
                            } else {
                                return __scope.succeed(.continue)
                            }
                        }
                    } then: {
                        return __scope.succeed(nil)
                    }
                }
                """#
        )
    }

    @Test("for binds tuple, case, and var patterns from each element")
    func forPatterns() {
        assertExpansion(
            #"""
            let program = #effect {
                for (index, item) in items.enumerated() {
                    #yield(log(index, item))
                }
                for case let value? in optionals {
                    #yield(log(value))
                }
                for var value in values {
                    value += 1
                    #yield(log(value))
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.forEach(items.enumerated()) { __element, __scope in
                        let (index, item) = __element
                        let __effect_0 = __scope.lift(__resolveYield(log(index, item)), { $0 })
                        return __scope.bind(__effect_0) { _ in
                            return __scope.succeed(.continue)
                        }
                    } then: {
                        return __scope.forEach(optionals) { __element, __scope in
                            guard case let value? = __element else {
                                return __scope.succeed(.continue)
                            }
                            let __effect_1 = __scope.lift(__resolveYield(log(value)), { $0 })
                            return __scope.bind(__effect_1) { _ in
                                return __scope.succeed(.continue)
                            }
                        } then: {
                            return __scope.forEach(values) { __element, __scope in
                                var value = __element
                                value += 1
                                let __effect_2 = __scope.lift(__resolveYield(log(value)), { $0 })
                                return __scope.bind(__effect_2) { _ in
                                    return __scope.succeed(.continue)
                                }
                            } then: {
                                return __scope.succeed(())
                            }
                        }
                    }
                }
                """#
        )
    }

    @Test("Labeled break and continue leave inner loops through return control values")
    func labeledLoops() {
        assertExpansion(
            #"""
            let program = #effect {
                outer: for row in rows {
                    for cell in row {
                        if #yield(isBlank(cell)) { continue outer }
                        if cell.isEnd { break outer }
                    }
                }
                return 0
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.forEach(rows) { row, __scope in
                        return __scope.forEach(row) { cell, __scope in
                            let __effect_0 = __scope.lift(__resolveYield(isBlank(cell)), { $0 })
                            return __scope.bind(__effect_0) { __yield_0 in
                                if __yield_0 {
                                    return __scope.succeed(.return(.continue))
                                }
                                if cell.isEnd {
                                    return __scope.succeed(.return(.break))
                                } else {
                                    return __scope.succeed(.continue)
                                }
                            }
                        } then: {
                            return __scope.succeed(.continue)
                        }
                    } then: {
                        return __scope.succeed(0)
                    }
                }
                """#
        )
    }

    @Test("while evaluates its conditions on every iteration of loop")
    func whileLoop() {
        assertExpansion(
            #"""
            let program = #effect {
                while let page = #yield(nextPage()), !page.isEmpty {
                    #yield(store(page))
                }
                return ()
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.loop { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(nextPage()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            if let page = __yield_0, !page.isEmpty {
                                let __effect_1 = __scope.lift(__resolveYield(store(page)), { $0 })
                                return __scope.bind(__effect_1) { _ in
                                    return __scope.succeed(.continue)
                                }
                            } else {
                                return __scope.succeed(.break)
                            }
                        }
                    } then: {
                        return __scope.succeed(())
                    }
                }
                """#
        )
    }

    @Test("repeat-while checks its condition after each iteration, also after continue")
    func repeatWhileLoop() {
        assertExpansion(
            #"""
            let program = #effect {
                repeat {
                    if #yield(skip()) { continue }
                    #yield(work())
                } while #yield(hasMore())
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.repeatWhile { __scope in
                        let __effect_1 = __scope.lift(__resolveYield(skip()), { $0 })
                        return __scope.bind(__effect_1) { __yield_1 in
                            if __yield_1 {
                                return __scope.succeed(.continue)
                            }
                            let __effect_0 = __scope.lift(__resolveYield(work()), { $0 })
                            return __scope.bind(__effect_0) { _ in
                                return __scope.succeed(.continue)
                            }
                        }
                    } condition: { __scope in
                        return __scope.lift(__resolveYield(hasMore()), { $0 })
                    } then: {
                        return __scope.succeed(())
                    }
                }
                """#
        )
    }

    @Test("Loops without #yield, return, or throw stay native")
    func nativeLoops() {
        assertExpansion(
            #"""
            let program = #effect {
                var sum = 0
                for value in values where value > 0 {
                    if value > 10 { break }
                    sum += value
                }
                while sum > 100 {
                    sum -= 1
                }
                return #yield(report(sum))
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    var sum = 0
                    for value in values where value > 0 {
                        if value > 10 { break }
                        sum += value
                    }
                    while sum > 100 {
                        sum -= 1
                    }
                    return __scope.lift(__resolveYield(report(sum)), { $0 })
                }
                """#
        )
    }

    @Test("The continuation after a loop that never ends normally traps")
    func endlessLoop() {
        assertExpansion(
            #"""
            let program = #effect {
                while true {
                    if #yield(isDone()) { return 1 }
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.loop { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(isDone()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            if __yield_0 {
                                return __scope.succeed(.return(1))
                            } else {
                                return __scope.succeed(.continue)
                            }
                        }
                    } then: {
                        fatalError()
                    }
                }
                """#
        )
    }

    @Test("A for loop's var bindings live in boxes when a #yield in the loop crosses them")
    func loopVariablesAcrossYield() {
        assertExpansion(
            #"""
            let program = #effect {
                var sum = 0
                for case .some(var item) in items {
                    item += #yield(bonus())
                    sum += item
                }
                for var x in values where #yield(isWanted(x)) {
                    x += 10
                    sum += x
                }
                return sum
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __box_sum = __FiberBox(0)
                    return __scope.forEach(items) { __element, __scope in
                        guard case .some(let item) = __element else {
                            return __scope.succeed(.continue)
                        }
                        let __box_item = __FiberBox(item)
                        let __effect_0 = __scope.lift(__resolveYield(bonus()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            __box_item.value += __yield_0
                            __box_sum.value += __box_item.value
                            return __scope.succeed(.continue)
                        }
                    } then: {
                        return __scope.forEach(values) { __element, __scope in
                            let __box_x = __FiberBox(__element)
                            let __effect_1 = __scope.lift(__resolveYield(isWanted(__box_x.value)), { $0 })
                            return __scope.bind(__effect_1) { __yield_1 in
                                guard __yield_1 else {
                                    return __scope.succeed(.continue)
                                }
                                __box_x.value += 10
                                __box_sum.value += __box_x.value
                                return __scope.succeed(.continue)
                            }
                        } then: {
                            return __scope.succeed(__box_sum.value)
                        }
                    }
                }
                """#
        )
    }
}
