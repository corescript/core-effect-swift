import SwiftSyntax

/// An `if` statement being lowered: its conditions, its branch, and what runs otherwise.
struct IfShape {
    enum ElseBranch {
        /// No `else`: control continues after the `if` statement.
        case none
        case block(CodeBlockItemListSyntax)
        case elseIf(IfExprSyntax)
        /// Lowered code that leaves the branch.
        case code(String)
    }

    var conditions: [ConditionElementSyntax]
    var body: CodeBlockItemListSyntax
    var elseBranch: ElseBranch

    init(_ expression: IfExprSyntax) {
        conditions = Array(expression.conditions)
        body = expression.body.statements
        switch expression.elseBody {
        case .codeBlock(let block): elseBranch = .block(block.statements)
        case .ifExpr(let elseIf): elseBranch = .elseIf(elseIf)
        case nil: elseBranch = .none
        }
    }

    init(
        conditions: [ConditionElementSyntax],
        body: CodeBlockItemListSyntax,
        elseBranch: ElseBranch
    ) {
        self.conditions = conditions
        self.body = body
        self.elseBranch = elseBranch
    }
}

extension BlockLowering {
    // MARK: if

    /// Lowers an `if` statement and the statements after it.
    ///
    /// When both branches can reach the statements after the `if`, those statements become a
    /// join continuation the branches call; when only the missing `else` can, they follow the
    /// `if` directly.
    func lowerIf(
        _ expression: IfExprSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        var shape = IfShape(expression)
        let context = expression.elseBody == nil ? context.explicit() : context
        checkPatternVariables(expression.conditions, usedIn: expression.body.statements)
        let thenFalls = mayFallThrough(expression.body.statements)
        let elseFalls: Bool
        switch expression.elseBody {
        case .codeBlock(let block): elseFalls = mayFallThrough(block.statements)
        case .ifExpr(let elseIf): elseFalls = mayFallThrough(ifExpr: elseIf)
        case nil: elseFalls = true
        }
        let splits = conditionsSplit(shape.conditions) != nil
        var prefix = ""
        var suffix = ""
        let tail: ListTail
        if rest.isEmpty {
            tail = context.tail
        } else if expression.elseBody == nil && !thenFalls && label == nil && !splits {
            suffix = "\n" + lower(rest, context.explicit())
            tail = .unreachable
        } else if !thenFalls && !elseFalls && label == nil {
            tail = .unreachable
        } else {
            let name = makeJoinName()
            prefix = joinDeclaration(name, lower(rest, context.explicit()))
            tail = .code("return \(name)()")
        }
        var branches = context.ending(with: tail)
        if let label {
            branches = branches.targeting(blockTarget(label, tail, context))
        }
        if case .none = shape.elseBranch, suffix.isEmpty, case .code(let code) = tail {
            shape.elseBranch = .code(code)
        }
        return prefix + lowerIfShape(shape, branches, after: suffix)
    }

    /// Lowers an `if` whose branches end with `context.tail`.
    ///
    /// A `#yield` in a condition after the first runs only when the conditions before it hold,
    /// so the conditions split into nested `if` statements there, sharing one `else`
    /// continuation.
    ///
    /// `after` follows the `if` statement, inside the continuation that runs it.
    func lowerIfShape(
        _ shape: IfShape,
        _ context: LoweringContext,
        after: String = ""
    ) -> String {
        let conditions = shape.conditions
        guard let split = conditionsSplit(conditions) else {
            let (yields, rendered) = renderConditions(conditions, context)
            let names = conditions.flatMap { boundNames(in: $0) }
            let body = lower(Array(shape.body)[...], context.shadowing(names))
            let elseCode = lowerElse(shape.elseBranch, context)
            return emitIf(yields, rendered, body: body, elseCode: elseCode, after: after, context)
        }
        var prefix = ""
        var elseBranch = shape.elseBranch
        switch elseBranch {
        case .block, .elseIf:
            let name = makeJoinName("__else")
            prefix = joinDeclaration(name, lowerElse(elseBranch, context) ?? "")
            elseBranch = .code("return \(name)()")
        case .none, .code:
            break
        }
        let leading = Array(conditions[..<split])
        let (yields, rendered) = renderConditions(leading, context)
        let inner = IfShape(
            conditions: Array(conditions[split...]),
            body: shape.body,
            elseBranch: elseBranch
        )
        let body = lowerIfShape(inner, context.shadowing(leading.flatMap { boundNames(in: $0) }))
        let elseCode = lowerElse(elseBranch, context)
        let code = emitIf(yields, rendered, body: body, elseCode: elseCode, after: after, context)
        return prefix + code
    }

    private func lowerElse(_ branch: IfShape.ElseBranch, _ context: LoweringContext) -> String? {
        switch branch {
        case .none:
            return nil
        case .block(let items):
            return lower(Array(items)[...], context)
        case .elseIf(let expression):
            var shape = IfShape(expression)
            if case .none = shape.elseBranch, case .code(let code) = context.tail {
                shape.elseBranch = .code(code)
            }
            checkPatternVariables(expression.conditions, usedIn: expression.body.statements)
            return lowerIfShape(shape, context)
        case .code(let code):
            return code
        }
    }

    /// `if <conditions> { body } else { elseCode }`, with the `#yield`s of the first condition
    /// run before it.
    private func emitIf(
        _ yields: [LiftedYield],
        _ conditions: String,
        body: String,
        elseCode: String?,
        after: String,
        _ context: LoweringContext
    ) -> String {
        let rendered = conditions
        var code = "if \(rendered) {\n\(body)\n}"
        if let elseCode {
            code += " else {\n\(elseCode)\n}"
        }
        return emitBinds(yields, body: code + after, context)
    }

    /// The index of the first condition after the first that contains a `#yield`.
    private func conditionsSplit(_ conditions: [ConditionElementSyntax]) -> Int? {
        conditions.indices.dropFirst().first { analysis.containsYield(conditions[$0]) }
    }

    /// The `#yield`s of the first condition and the conditions' source, each condition seeing
    /// the names the ones before it bind.
    private func renderConditions(
        _ conditions: [ConditionElementSyntax],
        _ context: LoweringContext
    ) -> ([LiftedYield], String) {
        guard let first = conditions.first else {
            return ([], "")
        }
        let lifted = lift(first, context)
        var scope = context
        var parts: [String] = []
        for (index, condition) in conditions.enumerated() {
            let node = index == 0 ? lifted.node : Syntax(condition)
            let element = node.as(ConditionElementSyntax.self) ?? condition
            parts.append(render(element.with(\.trailingComma, nil), scope))
            scope = scope.shadowing(boundNames(in: condition))
        }
        return (lifted.yields, parts.joined(separator: ", "))
    }

    // MARK: guard

    /// Lowers a `guard` statement and the statements after it.
    ///
    /// A `#yield` in a condition after the first splits the statement into consecutive `guard`
    /// statements with the same `else`.
    func lowerGuard(
        _ statement: GuardStmtSyntax,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        checkPatternVariables(statement.conditions, usedIn: rest)
        var groups: [[ConditionElementSyntax]] = []
        for condition in statement.conditions {
            if groups.isEmpty || analysis.containsYield(condition) {
                groups.append([condition])
            } else {
                groups[groups.count - 1].append(condition)
            }
        }
        return lowerGuards(groups[...], elseBody: statement.body.statements, rest: rest, context)
    }

    private func lowerGuards(
        _ groups: ArraySlice<[ConditionElementSyntax]>,
        elseBody: CodeBlockItemListSyntax,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        guard let group = groups.first else {
            return lower(rest, context)
        }
        let (yields, rendered) = renderConditions(group, context)
        let elseCode = lower(Array(elseBody)[...], context.ending(with: .unreachable))
        let next = lowerGuards(
            groups.dropFirst(),
            elseBody: elseBody,
            rest: rest,
            context.shadowing(group.flatMap { boundNames(in: $0) })
        )
        let code = "guard \(rendered) else {\n\(elseCode)\n}\n\(next)"
        return emitBinds(yields, body: code, context)
    }

    /// The target a labeled `if`, `switch`, or `do` gives `break`.
    func blockTarget(
        _ label: TokenSyntax,
        _ tail: ListTail,
        _ context: LoweringContext
    ) -> JumpTarget {
        JumpTarget(
            label: label.text,
            kind: .block(breakCode: tailCode(tail)),
            frameIndex: context.innermostFrame,
            takesUnlabeledBreak: false
        )
    }
}
