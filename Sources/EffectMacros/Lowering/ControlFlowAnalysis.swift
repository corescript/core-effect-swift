import SwiftSyntax

/// What a statement does that only a lowering can express.
struct ControlSummary {
    var hasYield = false
    var hasReturn = false
    /// A `throw` no enclosing `catch` inside the statement catches.
    var hasEscapingThrow = false
    /// A `break` or `continue` whose target is outside the statement.
    var hasEscapingJump = false

    var needsLowering: Bool { hasYield || hasReturn || hasEscapingThrow || hasEscapingJump }
}

/// Finds the control flow of one statement that leaves it, relative to that statement.
private final class ControlScanner: BlockVisitor {
    var summary = ControlSummary()
    private var loopLabels: [String?] = []
    private var switchDepth = 0
    private var labels: [String] = []
    private var catchAllDepth = 0

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        if yieldArgument(of: node) != nil {
            summary.hasYield = true
        }
        return super.visit(node)
    }

    override func visit(_ node: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {
        if yieldArgument(of: node) != nil {
            summary.hasYield = true
        }
        return super.visit(node)
    }

    override func visit(_ node: ReturnStmtSyntax) -> SyntaxVisitorContinueKind {
        summary.hasReturn = true
        return .visitChildren
    }

    override func visit(_ node: ThrowStmtSyntax) -> SyntaxVisitorContinueKind {
        if catchAllDepth == 0 {
            summary.hasEscapingThrow = true
        }
        return .visitChildren
    }

    override func visit(_ node: BreakStmtSyntax) -> SyntaxVisitorContinueKind {
        if let label = node.label {
            summary.hasEscapingJump = summary.hasEscapingJump || !labels.contains(label.text)
        } else if loopLabels.isEmpty && switchDepth == 0 {
            summary.hasEscapingJump = true
        }
        return .visitChildren
    }

    override func visit(_ node: ContinueStmtSyntax) -> SyntaxVisitorContinueKind {
        if let label = node.label {
            summary.hasEscapingJump =
                summary.hasEscapingJump || !loopLabels.contains(label.text)
        } else if loopLabels.isEmpty {
            summary.hasEscapingJump = true
        }
        return .visitChildren
    }

    override func visit(_ node: LabeledStmtSyntax) -> SyntaxVisitorContinueKind {
        labels.append(node.label.text)
        return .visitChildren
    }

    override func visitPost(_ node: LabeledStmtSyntax) {
        labels.removeLast()
    }

    override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
        enterLoop(node)
    }

    override func visitPost(_ node: ForStmtSyntax) {
        loopLabels.removeLast()
    }

    override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
        enterLoop(node)
    }

    override func visitPost(_ node: WhileStmtSyntax) {
        loopLabels.removeLast()
    }

    override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind {
        enterLoop(node)
    }

    override func visitPost(_ node: RepeatStmtSyntax) {
        loopLabels.removeLast()
    }

    override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind {
        switchDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: SwitchExprSyntax) {
        switchDepth -= 1
    }

    override func visit(_ node: DoStmtSyntax) -> SyntaxVisitorContinueKind {
        guard catchesEverything(node) else {
            return .visitChildren
        }
        catchAllDepth += 1
        walk(node.body)
        catchAllDepth -= 1
        for clause in node.catchClauses {
            walk(clause)
        }
        return .skipChildren
    }

    private func enterLoop(_ node: some SyntaxProtocol) -> SyntaxVisitorContinueKind {
        loopLabels.append(node.parent?.as(LabeledStmtSyntax.self)?.label.text)
        return .visitChildren
    }
}

/// Finds a `#yield` outside nested closures, functions, and effect blocks.
private final class YieldFinder: BlockVisitor {
    var found = false

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        found = found || yieldArgument(of: node) != nil
        return found ? .skipChildren : super.visit(node)
    }

    override func visit(_ node: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {
        found = found || yieldArgument(of: node) != nil
        return found ? .skipChildren : super.visit(node)
    }
}

/// The control-flow questions the lowering asks of statements, answered once per node.
final class ControlFlowAnalysis {
    private var summaries: [SyntaxIdentifier: ControlSummary] = [:]

    func summary(of node: some SyntaxProtocol) -> ControlSummary {
        if let summary = summaries[node.id] {
            return summary
        }
        let scanner = ControlScanner()
        scanner.walk(node)
        summaries[node.id] = scanner.summary
        return scanner.summary
    }

    func needsLowering(_ node: some SyntaxProtocol) -> Bool {
        summary(of: node).needsLowering
    }

    func containsYield(_ node: some SyntaxProtocol) -> Bool {
        let finder = YieldFinder()
        finder.walk(node)
        return finder.found
    }

    /// Whether lowering the statement creates continuation closures, which capture the
    /// variables declared before it.
    func createsClosures(_ item: CodeBlockItemSyntax) -> Bool {
        let statement = Statement(item)
        let node = statement.node
        if containsYield(node) || node.is(DeferStmtSyntax.self) {
            return true
        }
        guard needsLowering(node) else {
            return false
        }
        switch node.as(SyntaxEnum.self) {
        case .forStmt, .whileStmt, .repeatStmt:
            return true
        case .doStmt(let statement):
            return !statement.catchClauses.isEmpty || mayFallThrough(statement.body.statements)
                || createsClosures(in: statement.body.statements)
        case .ifExpr(let expression):
            return statement.label != nil || branchesCreateClosures(expression)
        case .switchExpr(let expression):
            return expression.cases.contains { element in
                guard let switchCase = element.as(SwitchCaseSyntax.self) else {
                    return true
                }
                return mayFallThrough(switchCase.statements, insideSwitchCase: true)
                    || createsClosures(in: switchCase.statements)
            }
        case .guardStmt(let statement):
            return createsClosures(in: statement.body.statements)
        default:
            return false
        }
    }

    func createsClosures(in items: some Sequence<CodeBlockItemSyntax>) -> Bool {
        items.contains { createsClosures($0) }
    }

    private func branchesCreateClosures(_ expression: IfExprSyntax) -> Bool {
        var fallingBranches = mayFallThrough(expression.body.statements) ? 1 : 0
        var nested = createsClosures(in: expression.body.statements)
        switch expression.elseBody {
        case .codeBlock(let block):
            fallingBranches += mayFallThrough(block.statements) ? 1 : 0
            nested = nested || createsClosures(in: block.statements)
        case .ifExpr(let elseIf):
            fallingBranches += mayFallThrough(ifExpr: elseIf) ? 1 : 0
            nested = nested || branchesCreateClosures(elseIf)
        case nil:
            return nested || fallingBranches == 1
        }
        return nested || fallingBranches >= 2
    }
}
