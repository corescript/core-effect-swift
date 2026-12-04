import SwiftSyntax

/// `#yield` statements, `return`, `throw`, `break`, and `continue`.
extension BlockLowering {
    func lowerExpressionStatement(
        _ item: CodeBlockItemSyntax,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let next = lower(rest, context)
        if let argument = yieldArgument(of: Statement(item).node),
            !Statement(item).node.is(ExprSyntax.self)
        {
            let lifted = lift(argument, context)
            let statement = LiftedYield(index: makeYieldIndex(), argument: lifted.expression)
            return emitBinds(lifted.yields + [statement], finalParameter: "_", body: next, context)
        }
        let lifted = lift(item, context)
        let text = lifted.node.trimmedDescription
        if let last = lifted.yields.last, [last.temporary, "_ = \(last.temporary)"].contains(text) {
            return emitBinds(lifted.yields, finalParameter: "_", body: next, context)
        }
        return emitBinds(lifted.yields, body: render(lifted.node, context) + "\n" + next, context)
    }

    func lowerImplicitReturn(_ value: ExprSyntax, _ context: LoweringContext) -> String {
        lowerReturnValue(value, context)
    }

    func lowerReturn(_ statement: ReturnStmtSyntax, _ context: LoweringContext) -> String {
        guard let expression = statement.expression else {
            return succeedCode(context.wrapping("()", from: 0))
        }
        return lowerReturnValue(expression, context)
    }

    private func lowerReturnValue(_ value: ExprSyntax, _ context: LoweringContext) -> String {
        emitValue(lift(value, context), wrap: { context.wrapping($0, from: 0) }, context)
    }

    /// The code that ends a scope with the value of `lifted`, wrapped by `wrap` to leave the
    /// scopes inside the block's.
    ///
    /// When the value is the result of its last `#yield` and needs no wrapping, that effect ends
    /// the scope itself: a continuation would only pass its value on, and one whose parameter is
    /// `Never` draws a "will never be executed" warning.
    func emitValue(
        _ lifted: LiftedNode,
        wrap: (String) -> String,
        _ context: LoweringContext
    ) -> String {
        if let last = lifted.yields.last, lifted.node.trimmedDescription == last.temporary,
            wrap(last.temporary) == last.temporary
        {
            let tail = "return \(liftCode(last, context))"
            return emitBinds(lifted.yields.dropLast(), body: tail, context)
        }
        let result = wrap(render(lifted.node, context))
        return emitBinds(lifted.yields, body: succeedCode(result), context)
    }

    func lowerThrow(_ statement: ThrowStmtSyntax, _ context: LoweringContext) -> String {
        let lifted = lift(statement.expression, context)
        let failure = "return __scope.fail(\(render(lifted.node, context)))"
        return emitBinds(lifted.yields, body: failure, context)
    }

    func lowerJump(
        _ keyword: TokenSyntax,
        label: TokenSyntax?,
        isBreak: Bool,
        _ context: LoweringContext
    ) -> String {
        let target = context.targets.last { target in
            if let label {
                return target.label == label.text
            }
            if isBreak {
                return target.takesUnlabeledBreak
            }
            if case .loop = target.kind {
                return true
            }
            return false
        }
        guard let target else {
            return ""
        }
        switch target.kind {
        case .loop:
            let control = isBreak ? ".break" : ".continue"
            return succeedCode(context.wrapping(control, from: target.frameIndex))
        case .region:
            return succeedCode(context.wrapping(".none", from: target.frameIndex))
        case .block(let breakCode):
            guard target.frameIndex == context.innermostFrame else {
                log.report(.jumpAcrossScope(keyword.text), at: keyword)
                return ""
            }
            return breakCode
        }
    }
}
