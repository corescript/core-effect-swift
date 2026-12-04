import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

@Suite("#yield")
struct YieldMacroTests {
    @Test("#yield outside every effect block is an error")
    func outsideBlock() {
        assertExpansion(
            #"""
            func total() -> Int {
                let value = #yield(load())
                return value
            }
            """#,
            expandsTo: #"""
                func total() -> Int {
                    let value = #yield(load())
                    return value
                }
                """#,
            diagnostics: [
                diagnostic(.yieldOutsideBlock, line: 2, column: 17)
            ],
            macros: ["yield"]
        )
    }

    @Test(
        "#yield expands to a placeholder when Swift checks a block's statements before lowering it"
    )
    func insideBlockBeforeLowering() {
        assertExpansion(
            #"""
            let program = #effect {
                defer { #yield(close()) }
                return 1
            }
            @EffectFn
            func run() -> Effect<Int, Never, NoRequirements> {
                defer { #yield(close()) }
                return 1
            }
            """#,
            expandsTo: #"""
                let program = #effect {
                    defer { __yieldPlaceholder(close()) }
                    return 1
                }
                @EffectFn
                func run() -> Effect<Int, Never, NoRequirements> {
                    defer { __yieldPlaceholder(close()) }
                    return 1
                }
                """#,
            macros: ["yield"]
        )
    }
}
