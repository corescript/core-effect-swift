import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct EffectMacrosPlugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [
        YieldMacro.self,
        EffectGenMacro.self,
        EffectFnMacro.self,
        ServiceMacro.self,
        LayerMacro.self,
        MergeLayersMacro.self,
        ProvideMacro.self,
        ProvideServiceMacro.self,
    ]
}
