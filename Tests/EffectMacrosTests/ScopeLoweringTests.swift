import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("do, catch, and defer in effect blocks")
struct ScopeLoweringTests {
    @Test("do/catch runs its body as a region and its catch clauses as a switch over the error")
    func doCatch() {
        assertExpansion(
            #"""
            let program = #effect {
                do {
                    let cart = #yield(load())
                    print(cart)
                } catch let error as StoreError {
                    #yield(log(error))
                } catch CartError.empty {
                    return 0
                }
                return 1
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.catch { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(load()), { $0 })
                        return __scope.bind(__effect_0) { cart in
                            print(cart)
                            return __scope.succeed(.none)
                        }
                    } handler: { error, __scope in
                        switch error {
                        case let error as StoreError:
                            let __effect_1 = __scope.lift(__resolveYield(log(error)), { $0 })
                            return __scope.bind(__effect_1) { _ in
                                return __scope.succeed(.none)
                            }
                        case CartError.empty:
                            return __scope.succeed(.some(0))
                        default:
                            return __scope.fail(error)
                        }
                    } then: {
                        return __scope.succeed(1)
                    }
                }
                """#
        )
    }

    @Test("A catch-all clause becomes the handler body")
    func doCatchAll() {
        assertExpansion(
            #"""
            let program = #effect {
                do {
                    _ = #yield(load())
                } catch {
                    throw AppError.wrapped(error)
                }
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.catch { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(load()), { $0 })
                        return __scope.bind(__effect_0) { _ in
                            return __scope.succeed(.none)
                        }
                    } handler: { error, __scope in
                        return __scope.fail(AppError.wrapped(error))
                    } then: {
                        return __scope.succeed(())
                    }
                }
                """#
        )
    }

    @Test("do throws(E) catches errors of E")
    func typedDoCatch() {
        assertExpansion(
            #"""
            let program = #effect {
                do throws(CartError) {
                    _ = #yield(load())
                } catch .empty {
                    return 0
                } catch {
                    throw error
                }
                return 1
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.catch(failing: CartError.self) { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(load()), { $0 })
                        return __scope.bind(__effect_0) { _ in
                            return __scope.succeed(.none)
                        }
                    } handler: { error, __scope in
                        switch error {
                        case .empty:
                            return __scope.succeed(.some(0))
                        default:
                            return __scope.fail(error)
                        }
                    } then: {
                        return __scope.succeed(1)
                    }
                }
                """#
        )
    }

    @Test("A do without catch scopes its declarations like a branch")
    func plainDo() {
        assertExpansion(
            #"""
            let program = #effect {
                do {
                    let cart = #yield(load())
                    print(cart)
                }
                return 1
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    let __join_0 = __scope.join {
                        return __scope.succeed(1)
                    }
                    do {
                        let __effect_0 = __scope.lift(__resolveYield(load()), { $0 })
                        return __scope.bind(__effect_0) { cart in
                            print(cart)
                            return __join_0()
                        }
                    }
                }
                """#
        )
    }

    @Test("break out of a labeled do continues after it")
    func labeledDo() {
        assertExpansion(
            #"""
            let program = #effect {
                checkout: do {
                    if #yield(isEmpty()) { break checkout }
                    #yield(pay())
                } catch {
                    return false
                }
                return true
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.catch { __scope in
                        let __effect_1 = __scope.lift(__resolveYield(isEmpty()), { $0 })
                        return __scope.bind(__effect_1) { __yield_1 in
                            if __yield_1 {
                                return __scope.succeed(.none)
                            }
                            let __effect_0 = __scope.lift(__resolveYield(pay()), { $0 })
                            return __scope.bind(__effect_0) { _ in
                                return __scope.succeed(.none)
                            }
                        }
                    } handler: { error, __scope in
                        return __scope.succeed(.some(false))
                    } then: {
                        return __scope.succeed(true)
                    }
                }
                """#
        )
    }

    @Test("defer finalizes the rest of its block, and may yield itself")
    func deferStatements() {
        assertExpansion(
            #"""
            let program = #effect {
                defer { print("done") }
                let file = #yield(open())
                defer {
                    #yield(file.close())
                }
                return #yield(file.read())
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.ensuring { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(open()), { $0 })
                        return __scope.bind(__effect_0) { file in
                            return __scope.ensuring { __scope in
                                let __effect_1 = __scope.lift(__resolveYield(file.read()), { $0 })
                                return __scope.bind(__effect_1) { __yield_1 in
                                    return __scope.succeed(.some(.some(__yield_1)))
                                }
                            } finalizer: { __scope in
                                let __effect_2 = __scope.lift(__resolveYield(file.close()), { $0 })
                                return __scope.bind(__effect_2) { _ in
                                    return __scope.succeed(())
                                }
                            } then: {
                                fatalError()
                            }
                        }
                    } finalizer: { __scope in
                        print("done")
                        return __scope.succeed(())
                    } then: {
                        fatalError()
                    }
                }
                """#
        )
    }

    @Test("return from a region inside a loop wraps once per scope it leaves")
    func returnFromRegionInLoop() {
        assertExpansion(
            #"""
            let program = #effect {
                for id in ids {
                    do {
                        if #yield(matches(id)) { return id }
                    } catch {
                        continue
                    }
                }
                return nil
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.forEach(ids) { id, __scope in
                        return __scope.catch { __scope in
                            let __effect_0 = __scope.lift(__resolveYield(matches(id)), { $0 })
                            return __scope.bind(__effect_0) { __yield_0 in
                                if __yield_0 {
                                    return __scope.succeed(.some(.return(id)))
                                } else {
                                    return __scope.succeed(.none)
                                }
                            }
                        } handler: { error, __scope in
                            return __scope.succeed(.some(.continue))
                        } then: {
                            return __scope.succeed(.continue)
                        }
                    } then: {
                        return __scope.succeed(nil)
                    }
                }
                """#
        )
    }

    @Test("A #yield in a catch guard runs only for the errors its pattern matches")
    func yieldInCatchGuard() {
        assertExpansion(
            #"""
            let program = #effect {
                do throws(CartError) {
                    throw CartError.missing(#yield(nextID()))
                } catch .missing(let id) where #yield(isKnown(id)) {
                    return id
                } catch {
                    return "unknown"
                }
                return "valid"
            }
            """#,
            expandsTo: #"""
                let program = Effect.__gen(name: nil, fileID: "Shop/Cart.swift", line: 1) { __scope in
                    return __scope.catch(failing: CartError.self) { __scope in
                        let __effect_0 = __scope.lift(__resolveYield(nextID()), { $0 })
                        return __scope.bind(__effect_0) { __yield_0 in
                            return __scope.fail(CartError.missing(__yield_0))
                        }
                    } handler: { error, __scope in
                        let __cases_0 = __scope.join {
                            switch error {
                            default:
                                return __scope.succeed(.some("unknown"))
                            }
                        }
                        switch error {
                        case .missing(let id) where true:
                            let __effect_1 = __scope.lift(__resolveYield(isKnown(id)), { $0 })
                            return __scope.bind(__effect_1) { __yield_1 in
                                guard __yield_1 else {
                                    return __cases_0()
                                }
                                return __scope.succeed(.some(id))
                            }
                        default:
                            return __cases_0()
                        }
                    } then: {
                        fatalError()
                    }
                }
                """#
        )
    }
}
