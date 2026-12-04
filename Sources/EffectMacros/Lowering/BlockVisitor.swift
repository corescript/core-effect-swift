import SwiftSyntax

/// The freestanding macros whose closures lower their own `#yield`s.
let effectBlockMacroNames: Set<String> = ["effect", "scoped", "scopedEffect"]

/// The effect blocks `@EffectFn` makes of an instance method's body, whose closures capture
/// `self`; they never appear nested in another block.
let methodBodyMacroNames: Set<String> = ["__effectFnBody", "__scopedEffectFnBody"]

/// The argument of `node` when it is a `#yield(…)`.
func yieldArgument(of node: some SyntaxProtocol) -> ExprSyntax? {
    if let macro = node.as(MacroExpansionExprSyntax.self), macro.macroName.text == "yield" {
        return macro.arguments.first?.expression
    }
    if let macro = node.as(MacroExpansionDeclSyntax.self), macro.macroName.text == "yield" {
        return macro.arguments.first?.expression
    }
    return nil
}

/// Whether `node` is a nested `#effect`, `#scoped`, or `#scopedEffect`.
func isEffectBlock(_ node: some SyntaxProtocol) -> Bool {
    if let macro = node.as(MacroExpansionExprSyntax.self) {
        return effectBlockMacroNames.contains(macro.macroName.text)
    }
    if let macro = node.as(MacroExpansionDeclSyntax.self) {
        return effectBlockMacroNames.contains(macro.macroName.text)
    }
    return false
}

/// The closure an effect block runs: its trailing closure or its last argument.
func blockBody(of node: some FreestandingMacroExpansionSyntax) -> ClosureExprSyntax? {
    node.trailingClosure ?? node.arguments.last?.expression.as(ClosureExprSyntax.self)
}

/// A visitor over the code of one effect block, skipping what nested closures, functions, types,
/// and effect blocks own: their `return`, `throw`, `break`, and `#yield` are not the block's.
class BlockVisitor: SyntaxVisitor {
    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: MemberBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        isEffectBlock(node) ? .skipChildren : .visitChildren
    }

    override func visit(_ node: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {
        isEffectBlock(node) ? .skipChildren : .visitChildren
    }
}

/// A statement of a block with its label and expression-statement wrapper removed.
struct Statement {
    let label: TokenSyntax?
    let node: Syntax

    init(_ item: CodeBlockItemSyntax) {
        var node = Syntax(item.item)
        var label: TokenSyntax?
        if let labeled = node.as(LabeledStmtSyntax.self) {
            label = labeled.label
            node = Syntax(labeled.statement)
        }
        if let wrapper = node.as(ExpressionStmtSyntax.self) {
            node = Syntax(wrapper.expression)
        }
        self.label = label
        self.node = node
    }
}

/// Whether a `catch` clause catches every error: it has no pattern, or binds the error to a
/// name or to `_`, without a `where` clause.
func catchesEverything(_ clause: CatchClauseSyntax) -> Bool {
    if clause.catchItems.isEmpty {
        return true
    }
    return clause.catchItems.contains { item in
        guard item.whereClause == nil, let pattern = item.pattern else {
            return false
        }
        let words = pattern.trimmedDescription.split(whereSeparator: \.isWhitespace)
        return words == ["_"] || (words.count == 2 && ["let", "var"].contains(words[0]))
    }
}

/// Whether a `do` statement has a `catch` clause that catches every error.
func catchesEverything(_ statement: DoStmtSyntax) -> Bool {
    statement.catchClauses.contains(where: catchesEverything)
}

/// Finds the effect blocks nested in a block, outside the blocks nested in them.
final class NestedBlockFinder: SyntaxVisitor {
    private var blocks: [MacroExpansionExprSyntax] = []

    static func blocks(in statements: CodeBlockItemListSyntax) -> [MacroExpansionExprSyntax] {
        let finder = NestedBlockFinder(viewMode: .sourceAccurate)
        finder.walk(statements)
        return finder.blocks
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        guard isEffectBlock(node) else {
            return .visitChildren
        }
        blocks.append(node)
        return .skipChildren
    }

    override func visit(_ node: MemberBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }
}
