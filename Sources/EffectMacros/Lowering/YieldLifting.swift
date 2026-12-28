import SwiftSyntax

/// A `#yield` lifted out of the statement it appeared in: its argument runs first, as the
/// effect `effect` names, and the continuation binds its result to `temporary`.
struct LiftedYield {
    let index: Int
    let argument: ExprSyntax

    var temporary: String { "__yield_\(index)" }
    var effect: String { "__effect_\(index)" }
}

/// Replaces each `#yield(argument)` of a statement with a temporary, innermost and leftmost
/// first, so the lowering can run the yielded effects in the order Swift would evaluate them.
final class YieldLifter: SyntaxRewriter {
    private(set) var yields: [LiftedYield] = []
    private let makeIndex: () -> Int

    init(makeIndex: @escaping () -> Int) {
        self.makeIndex = makeIndex
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> ExprSyntax {
        if isEffectBlock(node) {
            return ExprSyntax(node)
        }
        guard let argument = yieldArgument(of: node) else {
            return super.visit(node)
        }
        let lifted = LiftedYield(index: makeIndex(), argument: visit(argument).trimmed)
        yields.append(lifted)
        return ExprSyntax(DeclReferenceExprSyntax(baseName: .identifier(lifted.temporary)))
            .with(\.leadingTrivia, node.leadingTrivia)
            .with(\.trailingTrivia, node.trailingTrivia)
    }

    override func visit(_ node: ClosureExprSyntax) -> ExprSyntax {
        ExprSyntax(node)
    }
}

/// Reports the `#yield`s of one statement whose lifting would change what the statement does:
/// a `#yield` Swift would evaluate only conditionally, and a call Swift would evaluate before a
/// `#yield` that the lowering runs first.
final class YieldOrderChecker: BlockVisitor {
    private var yields: [AbsolutePosition] = []
    private var calls: [(node: Syntax, end: AbsolutePosition)] = []
    private var yieldDepth = 0
    private var log: DiagnosticLog
    private let root: SyntaxIdentifier

    private init(root: SyntaxIdentifier, log: DiagnosticLog) {
        self.root = root
        self.log = log
    }

    /// Checks the `#yield`s of `node`, which the lowering lifts out of it, and returns `log`
    /// with what it found.
    static func check(_ node: some SyntaxProtocol, log: DiagnosticLog) -> DiagnosticLog {
        let checker = YieldOrderChecker(root: node.id, log: log)
        checker.walk(node)
        for call in checker.calls where checker.yields.contains(where: { $0 >= call.end }) {
            checker.log.report(.yieldReordersCall(describe(call.node)), at: call.node)
        }
        return checker.log
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        guard yieldArgument(of: node) != nil else {
            if !isEffectBlock(node) && yieldDepth == 0 {
                calls.append((Syntax(node), node.endPositionBeforeTrailingTrivia))
            }
            return super.visit(node)
        }
        yields.append(node.positionAfterSkippingLeadingTrivia)
        checkConditional(node)
        yieldDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: MacroExpansionExprSyntax) {
        if yieldArgument(of: node) != nil {
            yieldDepth -= 1
        }
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        if yieldDepth == 0 {
            calls.append((Syntax(node), node.endPositionBeforeTrailingTrivia))
        }
        return .visitChildren
    }

    /// Reports `node` when an operator, optional chain, or `if` or `switch` expression between it
    /// and the lifted node makes Swift evaluate it only sometimes.
    private func checkConditional(_ node: MacroExpansionExprSyntax) {
        var child = Syntax(node)
        while child.id != root, let parent = child.parent {
            let isBranch = parent.is(CodeBlockItemSyntax.self) || parent.is(SwitchCaseSyntax.self)
            if isBranch && parent.id != root {
                log.report(.yieldInExpressionBranch, at: node)
                return
            }
            if let operatorText = conditionalOperator(in: parent, before: child) {
                log.report(.conditionalYield(after: operatorText), at: node)
                return
            }
            child = parent
        }
    }
}

/// The operator of `parent` that makes Swift evaluate `child` conditionally, if any.
private func conditionalOperator(in parent: Syntax, before child: Syntax) -> String? {
    if let sequence = parent.as(ExprListSyntax.self) {
        return shortCircuit(in: sequence, before: child)
    }
    if let infix = parent.as(InfixOperatorExprSyntax.self), child == Syntax(infix.rightOperand) {
        if let binary = infix.operator.as(BinaryOperatorExprSyntax.self),
            ["&&", "||", "??"].contains(binary.operator.text)
        {
            return binary.operator.text
        }
        if infix.operator.is(AssignmentExprSyntax.self), isOptionalChain(infix.leftOperand) {
            return "?."
        }
    }
    if let ternary = parent.as(TernaryExprSyntax.self), child != Syntax(ternary.condition) {
        return "?:"
    }
    if let ternary = parent.as(UnresolvedTernaryExprSyntax.self),
        child == Syntax(ternary.thenExpression)
    {
        return "?:"
    }
    if let call = parent.as(FunctionCallExprSyntax.self), child != Syntax(call.calledExpression),
        isOptionalChain(call.calledExpression)
    {
        return "?."
    }
    if let subscriptCall = parent.as(SubscriptCallExprSyntax.self),
        child != Syntax(subscriptCall.calledExpression),
        isOptionalChain(subscriptCall.calledExpression)
    {
        return "?."
    }
    return nil
}

/// The first short-circuiting operator before `child` in an unfolded operator sequence.
private func shortCircuit(in sequence: ExprListSyntax, before child: Syntax) -> String? {
    for element in sequence {
        if Syntax(element) == child {
            return nil
        }
        if let binary = element.as(BinaryOperatorExprSyntax.self),
            ["&&", "||", "??"].contains(binary.operator.text)
        {
            return binary.operator.text
        }
        if element.is(UnresolvedTernaryExprSyntax.self) {
            return "?:"
        }
        if element.is(AssignmentExprSyntax.self), let target = sequence.first,
            isOptionalChain(target)
        {
            return "?."
        }
    }
    return nil
}

/// Whether `expression` is a chain of member accesses and calls through an optional `?`.
private func isOptionalChain(_ expression: ExprSyntax) -> Bool {
    switch expression.as(ExprSyntaxEnum.self) {
    case .optionalChainingExpr:
        true
    case .memberAccessExpr(let access):
        access.base.map(isOptionalChain) ?? false
    case .functionCallExpr(let call):
        isOptionalChain(call.calledExpression)
    case .subscriptCallExpr(let subscriptCall):
        isOptionalChain(subscriptCall.calledExpression)
    case .forceUnwrapExpr(let unwrap):
        isOptionalChain(unwrap.expression)
    default:
        false
    }
}

/// A short description of a call for a diagnostic, such as `count()` or `#line`.
private func describe(_ call: Syntax) -> String {
    if let call = call.as(FunctionCallExprSyntax.self) {
        return "\(call.calledExpression.trimmedDescription)(…)"
    }
    if let macro = call.as(MacroExpansionExprSyntax.self) {
        return "#\(macro.macroName.text)"
    }
    return call.trimmedDescription
}
