import SwiftSyntaxBuilder
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import SwiftSyntaxMacrosGenericTestSupport
import Testing

@testable import EffectMacros

/// The macros under test, by the names the `Effect` module declares them with.
let effectMacros: [String: MacroSpec] = [
    "yield": MacroSpec(type: YieldMacro.self),
    "effect": MacroSpec(type: EffectGenMacro.self),
    "scoped": MacroSpec(type: EffectGenMacro.self),
    "scopedEffect": MacroSpec(type: EffectGenMacro.self),
    "__effectFnBody": MacroSpec(type: EffectGenMacro.self),
    "__scopedEffectFnBody": MacroSpec(type: EffectGenMacro.self),
    "EffectFn": MacroSpec(type: EffectFnMacro.self),
    "Service": MacroSpec(type: ServiceMacro.self, conformances: ["ServiceKey"]),
    "Layer": MacroSpec(type: LayerMacro.self),
    "mergeLayers": MacroSpec(type: MergeLayersMacro.self),
    "provide": MacroSpec(type: ProvideMacro.self),
    "provideService": MacroSpec(type: ProvideServiceMacro.self),
]

/// Asserts that `source`, in the file `Shop/Cart.swift`, expands to `expanded` and reports
/// `diagnostics`, using only the macros named in `macros` when given.
func assertExpansion(
    _ source: String,
    expandsTo expanded: String,
    diagnostics: [DiagnosticSpec] = [],
    macros: [String]? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let specs = macros.map { names in effectMacros.filter { names.contains($0.key) } }
    assertMacroExpansion(
        source,
        expandedSource: expanded,
        diagnostics: diagnostics,
        macroSpecs: specs ?? effectMacros,
        testModuleName: "Shop",
        testFileName: "Cart.swift",
        failureHandler: { failure in
            Issue.record(Comment(rawValue: failure.message), sourceLocation: sourceLocation)
        }
    )
}

/// The expected diagnostic `message` at `line` and `column` of the source.
func diagnostic(_ message: EffectMacroMessage, line: Int, column: Int) -> DiagnosticSpec {
    DiagnosticSpec(message: message.message, line: line, column: column)
}
