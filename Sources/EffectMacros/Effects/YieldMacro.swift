public import SwiftSyntax
import SwiftSyntaxBuilder
public import SwiftSyntaxMacros

/// `#yield(…)`: runs an effect or reads a service inside an effect block.
///
/// The block macros lower every `#yield` in their statements themselves, so this macro expands
/// only in two cases. Outside every effect block, it reports the misplaced `#yield`. Inside one,
/// it expands while Swift type-checks the block's statements before the block macro runs, which
/// it does for the body of a `defer`; there it expands to `__yieldPlaceholder(…)`, which has the
/// type the `#yield` has and is never run, because the block's lowering replaces it.
public struct YieldMacro: ExpressionMacro {
    /// The placeholder inside an effect block, or the error outside one.
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        let isInBlock = context.lexicalContext.contains { node in
            isEffectBlock(node) || isEffectFunction(node)
        }
        guard isInBlock, let argument = node.arguments.first?.expression else {
            throw diagnosticsError(.yieldOutsideBlock, at: node)
        }
        return "__yieldPlaceholder(\(argument.trimmed))"
    }
}

/// Whether `node` is a function `@EffectFn` is attached to.
private func isEffectFunction(_ node: Syntax) -> Bool {
    node.as(FunctionDeclSyntax.self)?.attributes.contains { attribute in
        attribute.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "EffectFn"
    } ?? false
}
