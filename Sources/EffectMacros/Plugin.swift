import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct EffectMacrosPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [
        YieldMacro.self,
        EffectGenMacro.self,
        EffectFnMacro.self,
    ]
}
