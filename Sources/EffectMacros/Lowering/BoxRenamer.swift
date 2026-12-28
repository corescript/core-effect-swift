import SwiftSyntax

/// The name of the box a lifted variable lives in.
func boxName(_ variable: String) -> String {
    "__box_\(variable)"
}

/// Rewrites every use of a boxed variable `x` to `__box_x.value`, respecting the declarations
/// that shadow it: closure parameters, pattern bindings, and later declarations of the same name.
final class BoxRenamer: SyntaxRewriter {
    private var boxed: Set<String>
    private let nestedBlocks: [String: ExprSyntax]

    /// A renamer for `boxed` that also replaces each effect block in `nestedBlocks` with its
    /// lowering.
    init(boxed: Set<String>, nestedBlocks: [String: ExprSyntax] = [:]) {
        self.boxed = boxed
        self.nestedBlocks = nestedBlocks
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: MacroExpansionExprSyntax) -> ExprSyntax {
        guard isEffectBlock(node), let lowered = nestedBlocks[node.trimmedDescription] else {
            return super.visit(node)
        }
        return visit(lowered)
            .with(\.leadingTrivia, node.leadingTrivia)
            .with(\.trailingTrivia, node.trailingTrivia)
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> ExprSyntax {
        let name = node.baseName.identifier?.name ?? node.baseName.text
        guard node.argumentNames == nil, boxed.contains(name) else {
            return ExprSyntax(node)
        }
        return boxedValue(name, trivia: node)
    }

    override func visit(_ node: MemberAccessExprSyntax) -> ExprSyntax {
        guard let base = node.base else {
            return ExprSyntax(node)
        }
        return ExprSyntax(node.with(\.base, visit(base)))
    }

    override func visit(_ node: KeyPathExprSyntax) -> ExprSyntax {
        ExprSyntax(node)
    }

    override func visit(_ node: MemberBlockSyntax) -> MemberBlockSyntax {
        node
    }

    override func visit(_ node: CodeBlockItemListSyntax) -> CodeBlockItemListSyntax {
        let outer = boxed
        defer { boxed = outer }
        var items: [CodeBlockItemSyntax] = []
        for item in node {
            items.append(visit(item))
            boxed.subtract(declaredNames(by: item))
        }
        return CodeBlockItemListSyntax(items)
    }

    override func visit(_ node: ClosureExprSyntax) -> ExprSyntax {
        let outer = boxed
        defer { boxed = outer }
        var closure = node
        if let signature = node.signature {
            closure.signature = visit(signature)
            boxed.subtract(parameterNames(of: signature))
        }
        closure.statements = visit(node.statements)
        return ExprSyntax(closure)
    }

    override func visit(_ node: ClosureCaptureSyntax) -> ClosureCaptureSyntax {
        let name = plainName(node.name)
        guard node.initializer == nil, boxed.contains(name) else {
            return super.visit(node)
        }
        return node.with(\.initializer, initializer(for: name))
    }

    override func visit(_ node: FunctionDeclSyntax) -> DeclSyntax {
        let outer = boxed
        defer { boxed = outer }
        boxed.subtract(node.signature.parameterClause.parameters.map(parameterName))
        return super.visit(node)
    }

    override func visit(_ node: OptionalBindingConditionSyntax) -> OptionalBindingConditionSyntax {
        let names = boundNames(in: node.pattern)
        guard node.initializer == nil, names.count == 1, boxed.contains(names[0]) else {
            return super.visit(node)
        }
        return node.with(\.initializer, initializer(for: names[0]))
    }

    override func visit(_ node: ConditionElementListSyntax) -> ConditionElementListSyntax {
        let outer = boxed
        defer { boxed = outer }
        return ConditionElementListSyntax(visitSequentially(node))
    }

    override func visit(_ node: IfExprSyntax) -> ExprSyntax {
        let outer = boxed
        defer { boxed = outer }
        var expression = node
        expression.conditions = ConditionElementListSyntax(visitSequentially(node.conditions))
        expression.body = visit(node.body)
        boxed = outer
        switch node.elseBody {
        case .ifExpr(let elseIf):
            expression.elseBody = .ifExpr(visit(elseIf).cast(IfExprSyntax.self))
        case .codeBlock(let block):
            expression.elseBody = .codeBlock(visit(block))
        case nil:
            break
        }
        return ExprSyntax(expression)
    }

    override func visit(_ node: WhileStmtSyntax) -> StmtSyntax {
        let outer = boxed
        defer { boxed = outer }
        var statement = node
        statement.conditions = ConditionElementListSyntax(visitSequentially(node.conditions))
        statement.body = visit(node.body)
        return StmtSyntax(statement)
    }

    override func visit(_ node: GuardStmtSyntax) -> StmtSyntax {
        let outer = boxed
        defer { boxed = outer }
        var statement = node
        statement.body = visit(node.body)
        statement.conditions = ConditionElementListSyntax(visitSequentially(node.conditions))
        return StmtSyntax(statement)
    }

    override func visit(_ node: ForStmtSyntax) -> StmtSyntax {
        let outer = boxed
        defer { boxed = outer }
        var statement = node
        statement.sequence = visit(node.sequence)
        boxed.subtract(boundNames(in: node.pattern))
        statement.whereClause = node.whereClause.map { visit($0) }
        statement.body = visit(node.body)
        return StmtSyntax(statement)
    }

    override func visit(_ node: SwitchCaseSyntax) -> SwitchCaseSyntax {
        guard case .case(let label) = node.label else {
            return super.visit(node)
        }
        let outer = boxed
        defer { boxed = outer }
        let items = label.caseItems.map { item in
            var renamed = item
            renamed.pattern = visit(item.pattern)
            boxed = outer.subtracting(boundNames(in: item.pattern))
            renamed.whereClause = item.whereClause.map { visit($0) }
            boxed = outer
            return renamed
        }
        boxed.subtract(label.caseItems.flatMap { boundNames(in: $0.pattern) })
        var switchCase = node
        switchCase.label = .case(label.with(\.caseItems, SwitchCaseItemListSyntax(items)))
        switchCase.statements = visit(node.statements)
        return switchCase
    }

    override func visit(_ node: CatchClauseSyntax) -> CatchClauseSyntax {
        let outer = boxed
        defer { boxed = outer }
        if node.catchItems.isEmpty || node.catchItems.contains(where: { $0.pattern == nil }) {
            boxed.remove("error")
        }
        boxed.subtract(node.catchItems.flatMap { $0.pattern.map(boundNames) ?? [] })
        return super.visit(node)
    }

    private func visitSequentially(_ conditions: ConditionElementListSyntax)
        -> [ConditionElementSyntax]
    {
        conditions.map { element in
            let renamed = visit(element)
            boxed.subtract(boundNames(in: element))
            return renamed
        }
    }

    private func boxedValue(_ name: String, trivia node: some SyntaxProtocol) -> ExprSyntax {
        ExprSyntax(
            MemberAccessExprSyntax(
                base: DeclReferenceExprSyntax(baseName: .identifier(boxName(name))),
                declName: DeclReferenceExprSyntax(baseName: .identifier("value"))
            )
        )
        .with(\.leadingTrivia, node.leadingTrivia)
        .with(\.trailingTrivia, node.trailingTrivia)
    }

    private func initializer(for name: String) -> InitializerClauseSyntax {
        InitializerClauseSyntax(
            equal: .equalToken(leadingTrivia: .space, trailingTrivia: .space),
            value: boxedValue(name, trivia: DeclReferenceExprSyntax(baseName: .identifier(name)))
        )
    }
}

/// The names a closure signature binds: its parameters and its capture list.
private func parameterNames(of signature: ClosureSignatureSyntax) -> [String] {
    var names = signature.capture?.items.map { plainName($0.name) } ?? []
    switch signature.parameterClause {
    case .simpleInput(let parameters):
        names += parameters.map { plainName($0.name) }
    case .parameterClause(let clause):
        names += clause.parameters.map { plainName($0.secondName ?? $0.firstName) }
    case nil:
        break
    }
    return names
}

private func parameterName(_ parameter: FunctionParameterSyntax) -> String {
    plainName(parameter.secondName ?? parameter.firstName)
}
