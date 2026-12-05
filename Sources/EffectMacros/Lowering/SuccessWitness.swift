import SwiftSyntax
import SwiftSyntaxBuilder

/// A nested effect block's body as Swift type-checked it before the outer block was lowered.
///
/// `__nestedBlock` infers the nested block's success type from this closure: each `#yield(x)`
/// becomes `__yieldPlaceholder(x)` and each block nested in it a `__blockPlaceholder` or
/// `__scopedBlockPlaceholder` with the channels it names. The closure never runs.
func successWitness(of body: ClosureExprSyntax) -> String {
    let statements = WitnessRewriter().rewrite(body.statements).trimmedDescription
    let capture = body.signature?.capture.map { " \($0.trimmedDescription) in" } ?? ""
    return "{\(capture)\n\(statements)\n}"
}

private final class WitnessRewriter: SyntaxRewriter {
    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> ExprSyntax {
        guard let replacement = placeholder(for: node) else {
            return super.visit(node)
        }
        return
            replacement
            .with(\.leadingTrivia, node.leadingTrivia)
            .with(\.trailingTrivia, node.trailingTrivia)
    }

    override func visit(_ node: CodeBlockItemSyntax) -> CodeBlockItemSyntax {
        guard let macro = node.item.as(MacroExpansionDeclSyntax.self),
            let replacement = placeholder(for: macro)
        else {
            return super.visit(node)
        }
        return node.with(\.item, .expr(replacement.with(\.leadingTrivia, macro.leadingTrivia)))
    }

    private func placeholder(for node: some FreestandingMacroExpansionSyntax) -> ExprSyntax? {
        if let argument = yieldArgument(of: node) {
            return "__yieldPlaceholder(\(visit(argument).trimmed))"
        }
        guard isEffectBlock(node), let body = blockBody(of: node) else {
            return nil
        }
        let function =
            node.macroName.text == "scopedEffect"
            ? "__scopedBlockPlaceholder" : "__blockPlaceholder"
        let channels = node.arguments.compactMap { argument -> String? in
            guard let label = argument.label?.text, ["failing", "requiring"].contains(label)
            else {
                return nil
            }
            return "\(label): \(visit(argument.expression).trimmedDescription)"
        }
        let arguments = channels.isEmpty ? "" : "(\(channels.joined(separator: ", ")))"
        return "\(raw: function)\(raw: arguments) \(raw: successWitness(of: body))"
    }
}
