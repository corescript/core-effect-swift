import SwiftSyntax

/// The functions that never return, whose call ends a branch as surely as a `return`.
private let neverReturningFunctions: Set<String> = [
    "fatalError", "preconditionFailure", "abort", "exit",
]

/// Whether control can reach the end of `items` and continue after them.
///
/// The answer is syntactic and conservative: `true` unless the last statement always leaves.
/// Inside a `switch` case an unlabeled `break` leaves only the `switch`, so it falls out of the
/// case.
func mayFallThrough(
    _ items: some BidirectionalCollection<CodeBlockItemSyntax>,
    insideSwitchCase: Bool = false
) -> Bool {
    guard let last = items.last else {
        return true
    }
    let statement = Statement(last)
    return mayFallThrough(
        statement: statement.node,
        isLabeled: statement.label != nil,
        insideSwitchCase: insideSwitchCase
    )
}

/// Whether control can reach the end of one statement and continue after it.
func mayFallThrough(
    statement node: Syntax,
    isLabeled: Bool = false,
    insideSwitchCase: Bool = false
) -> Bool {
    switch node.as(SyntaxEnum.self) {
    case .returnStmt, .throwStmt, .continueStmt, .fallThroughStmt:
        return false
    case .breakStmt(let statement):
        return insideSwitchCase && statement.label == nil
    case .ifExpr(let expression):
        return isLabeled || mayFallThrough(ifExpr: expression, insideSwitchCase: insideSwitchCase)
    case .switchExpr(let expression):
        return isLabeled || switchMayFallOut(expression)
    case .doStmt(let statement):
        let body = mayFallThrough(statement.body.statements, insideSwitchCase: insideSwitchCase)
        return isLabeled || body
            || statement.catchClauses.contains {
                mayFallThrough($0.body.statements, insideSwitchCase: insideSwitchCase)
            }
    case .whileStmt(let loop):
        return !isEndless(loop.conditions.trimmedDescription, body: loop.body)
    case .repeatStmt(let loop):
        return !isEndless(loop.condition.trimmedDescription, body: loop.body)
    case .functionCallExpr(let call):
        let name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
        return !neverReturningFunctions.contains(name ?? "")
    default:
        return true
    }
}

/// Whether control can reach the end of an `if` statement.
func mayFallThrough(ifExpr expression: IfExprSyntax, insideSwitchCase: Bool = false) -> Bool {
    if mayFallThrough(expression.body.statements, insideSwitchCase: insideSwitchCase) {
        return true
    }
    switch expression.elseBody {
    case .codeBlock(let block):
        return mayFallThrough(block.statements, insideSwitchCase: insideSwitchCase)
    case .ifExpr(let elseIf):
        return mayFallThrough(ifExpr: elseIf, insideSwitchCase: insideSwitchCase)
    case nil:
        return true
    }
}

/// Whether control can leave a `switch` statement normally, from any of its cases.
func switchMayFallOut(_ expression: SwitchExprSyntax) -> Bool {
    expression.cases.contains { element in
        guard let switchCase = element.as(SwitchCaseSyntax.self) else {
            return true
        }
        return mayFallThrough(switchCase.statements, insideSwitchCase: true)
    }
}

/// Whether a loop runs until a `return` or `throw` leaves it: its condition is `true` and it
/// contains no `break`.
private func isEndless(_ condition: String, body: CodeBlockSyntax) -> Bool {
    let breaks = body.tokens(viewMode: .sourceAccurate).contains {
        $0.tokenKind == .keyword(.break)
    }
    return condition == "true" && !breaks
}
