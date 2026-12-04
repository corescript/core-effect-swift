import SwiftSyntax

/// Reports the constructs an effect block cannot contain, wherever they are in it: `#yield` in
/// a nested closure or function, `await`, and assignments to variables declared outside it.
final class BlockScanner: SyntaxVisitor {
    private(set) var log: DiagnosticLog
    private let localNames: Set<String>
    private var nestedDepth = 0

    private init(localNames: Set<String>, log: DiagnosticLog) {
        self.localNames = localNames
        self.log = log
        super.init(viewMode: .sourceAccurate)
    }

    /// Scans `statements` and returns `log` with what it found.
    static func scan(_ statements: CodeBlockItemListSyntax, log: DiagnosticLog) -> DiagnosticLog {
        let collector = LocalNameCollector()
        collector.walk(statements)
        let scanner = BlockScanner(localNames: collector.names, log: log)
        scanner.walk(statements)
        return scanner.log
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        nestedDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: ClosureExprSyntax) {
        nestedDepth -= 1
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        let isEffectFn = node.attributes.contains {
            $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "EffectFn"
        }
        if isEffectFn {
            log.report(.effectFnInBlock, at: node.name)
        }
        nestedDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: FunctionDeclSyntax) {
        nestedDepth -= 1
    }

    override func visit(_ node: AccessorBlockSyntax) -> SyntaxVisitorContinueKind {
        nestedDepth += 1
        return .visitChildren
    }

    override func visitPost(_ node: AccessorBlockSyntax) {
        nestedDepth -= 1
    }

    override func visit(_ node: MemberBlockSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind {
        checkYield(node)
    }

    override func visit(_ node: MacroExpansionDeclSyntax) -> SyntaxVisitorContinueKind {
        checkYield(node)
    }

    override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
        if nestedDepth == 0 {
            log.report(.awaitInBlock, at: node.awaitKeyword)
        }
        return .visitChildren
    }

    override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind {
        if nestedDepth == 0, let awaitKeyword = node.awaitKeyword {
            log.report(.awaitInBlock, at: awaitKeyword)
        }
        return .visitChildren
    }

    override func visit(_ node: VariableDeclSyntax) -> SyntaxVisitorContinueKind {
        if nestedDepth == 0, let async = node.modifiers.first(where: { $0.name.text == "async" }) {
            log.report(.awaitInBlock, at: async)
        }
        return .visitChildren
    }

    override func visit(_ node: SequenceExprSyntax) -> SyntaxVisitorContinueKind {
        let elements = Array(node.elements)
        for (index, element) in elements.enumerated().dropFirst() where isAssignment(element) {
            checkMutation(of: elements[index - 1])
        }
        return .visitChildren
    }

    override func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
        if isAssignment(node.operator) {
            checkMutation(of: node.leftOperand)
        }
        return .visitChildren
    }

    override func visit(_ node: InOutExprSyntax) -> SyntaxVisitorContinueKind {
        checkMutation(of: node.expression)
        return .visitChildren
    }

    private func checkYield(_ node: some FreestandingMacroExpansionSyntax)
        -> SyntaxVisitorContinueKind
    {
        if isEffectBlock(node) {
            return .skipChildren
        }
        if nestedDepth > 0 && yieldArgument(of: node) != nil {
            log.report(.yieldInNestedClosure, at: node)
        }
        return .visitChildren
    }

    private func checkMutation(of target: ExprSyntax) {
        if let tuple = target.as(TupleExprSyntax.self) {
            for element in tuple.elements {
                checkMutation(of: element.expression)
            }
            return
        }
        guard let root = rootReference(of: target) else {
            return
        }
        if case .dollarIdentifier = root.baseName.tokenKind {
            return  // `$0` is a parameter of a closure nested in the block.
        }
        let name = plainName(root.baseName)
        if !localNames.contains(name) && name != "self" {
            log.report(.outerMutation(name), at: target)
        }
    }
}

/// Whether an operator assigns: `=` or a compound operator like `+=`.
///
/// The compiler folds the standard operators before a macro sees them, so unfolded sequences
/// remain only around custom operators.
private func isAssignment(_ element: ExprSyntax) -> Bool {
    if element.is(AssignmentExprSyntax.self) {
        return true
    }
    guard let binary = element.as(BinaryOperatorExprSyntax.self) else {
        return false
    }
    let text = binary.operator.text
    return text.hasSuffix("=") && !["==", "!=", "<=", ">=", "===", "!==", "~="].contains(text)
}

/// The variable at the root of an assignable expression: `x` in `x.items[0].name`.
private func rootReference(of expression: ExprSyntax) -> DeclReferenceExprSyntax? {
    switch expression.as(ExprSyntaxEnum.self) {
    case .declReferenceExpr(let reference):
        reference
    case .memberAccessExpr(let access):
        access.base.flatMap(rootReference)
    case .subscriptCallExpr(let subscriptCall):
        rootReference(of: subscriptCall.calledExpression)
    case .forceUnwrapExpr(let unwrap):
        rootReference(of: unwrap.expression)
    case .optionalChainingExpr(let chain):
        rootReference(of: chain.expression)
    default:
        nil
    }
}

/// Reports each `try` whose error would leave the effect block: the lowering runs the block as
/// non-throwing continuations, so only a `do` statement the lowering keeps unchanged, with a
/// `catch` that catches everything, can handle it.
final class TryScanner: BlockVisitor {
    private(set) var log: DiagnosticLog
    private let analysis: ControlFlowAnalysis
    private var unchanged: [Bool] = []

    private init(analysis: ControlFlowAnalysis, log: DiagnosticLog) {
        self.analysis = analysis
        self.log = log
    }

    /// Scans `statements` and returns `log` with what it found.
    static func scan(
        _ statements: CodeBlockItemListSyntax,
        analysis: ControlFlowAnalysis,
        log: DiagnosticLog
    ) -> DiagnosticLog {
        let scanner = TryScanner(analysis: analysis, log: log)
        scanner.walk(statements)
        return scanner.log
    }

    private var isUnchanged: Bool { unchanged.contains(true) }

    override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
        unchanged.append(!isUnchanged && !analysis.needsLowering(Statement(node).node))
        return .visitChildren
    }

    override func visitPost(_ node: CodeBlockItemSyntax) {
        unchanged.removeLast()
    }

    override func visit(_ node: DoStmtSyntax) -> SyntaxVisitorContinueKind {
        guard isUnchanged, catchesEverything(node) else {
            return .visitChildren
        }
        for clause in node.catchClauses {
            walk(clause)
        }
        return .skipChildren
    }

    override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
        if node.questionOrExclamationMark == nil {
            log.report(.tryInBlock, at: node.tryKeyword)
        }
        return .visitChildren
    }
}
