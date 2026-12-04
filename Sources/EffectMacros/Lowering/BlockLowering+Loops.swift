import SwiftSyntax

/// Loops containing `#yield`, `return`, `throw`, or a jump out of them run on the trampoline: the
/// body becomes a closure over a nested `__scope` whose `Success` is `__LoopControl<Enclosing>`,
/// so `continue`, `break`, and `return` are values the loop helper acts on.
extension BlockLowering {
    func lowerFor(
        _ loop: ForStmtSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let sequence = lift(loop.sequence, context)
        var body = loopBodyContext(label, context).shadowing(boundNames(in: loop.pattern))
        let (parameter, prelude) = elementBinding(loop, context, &body)
        var bodyCode = lower(Array(loop.body.statements)[...], body)
        if let whereClause = loop.whereClause {
            let condition = lift(whereClause.condition, body)
            let skip = succeedCode(".continue")
            let guarded = "guard \(render(condition.node, body)) else {\n\(skip)\n}\n\(bodyCode)"
            bodyCode = emitBinds(condition.yields, body: guarded, body)
        }
        let code = """
            return __scope.forEach(\(render(sequence.node, context))) { \(parameter), __scope in
            \(prelude)\(bodyCode)
            } then: {
            \(continuation(rest, context, after: loop))
            }
            """
        return emitBinds(sequence.yields, body: code, context)
    }

    func lowerWhile(
        _ loop: WhileStmtSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        checkPatternVariables(loop.conditions, usedIn: loop.body.statements)
        let body = loopBodyContext(label, context)
        let shape = IfShape(
            conditions: Array(loop.conditions),
            body: loop.body.statements,
            elseBranch: .code(succeedCode(".break"))
        )
        let bodyCode =
            loop.conditions.trimmedDescription == "true"
            ? lower(Array(loop.body.statements)[...], body)
            : lowerIfShape(shape, body)
        return """
            return __scope.loop { __scope in
            \(bodyCode)
            } then: {
            \(continuation(rest, context, after: loop))
            }
            """
    }

    func lowerRepeat(
        _ loop: RepeatStmtSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let bodyCode = lower(Array(loop.body.statements)[...], loopBodyContext(label, context))
        let condition = lift(loop.condition, context)
        let conditionCode = emitBinds(
            condition.yields,
            body: succeedCode(render(condition.node, context)),
            context
        )
        return """
            return __scope.repeatWhile { __scope in
            \(bodyCode)
            } condition: { __scope in
            \(conditionCode)
            } then: {
            \(continuation(rest, context, after: loop))
            }
            """
    }

    /// The code after a loop or scope helper: the rest of the list, or the list's tail.
    ///
    /// When the statement never completes normally its helper never calls this code, but a
    /// closure must still return, so it traps.
    func continuation(
        _ rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext,
        after statement: some SyntaxProtocol
    ) -> String {
        guard mayFallThrough(statement: Syntax(statement)) else {
            return "fatalError()"
        }
        return rest.isEmpty ? closureTailCode(context.tail) : lower(rest, context)
    }

    private func loopBodyContext(
        _ label: TokenSyntax?,
        _ context: LoweringContext
    ) -> LoweringContext {
        let target = JumpTarget(
            label: label?.text,
            kind: .loop,
            frameIndex: context.frames.count,
            takesUnlabeledBreak: true
        )
        return context.entering(.loop, tail: .code(succeedCode(".continue"))).targeting(target)
    }

    /// The closure parameter a `for` body binds each element to, and the statements that bind
    /// the loop's pattern from it.
    private func elementBinding(
        _ loop: ForStmtSyntax,
        _ context: LoweringContext,
        _ body: inout LoweringContext
    ) -> (parameter: String, prelude: String) {
        let pattern = loop.pattern
        let annotation = loop.typeAnnotation?.trimmedDescription ?? ""
        if loop.caseKeyword != nil {
            let skip = succeedCode(".continue")
            let match = "case \(render(pattern, context))\(annotation) = __element"
            return ("__element", "guard \(match) else {\n\(skip)\n}\n")
        }
        if annotation.isEmpty, pattern.is(IdentifierPatternSyntax.self) {
            return (pattern.trimmedDescription, "")
        }
        if annotation.isEmpty, pattern.is(WildcardPatternSyntax.self) {
            return ("_", "")
        }
        if let binding = pattern.as(ValueBindingPatternSyntax.self),
            binding.bindingSpecifier.tokenKind == .keyword(.var),
            let identifier = binding.pattern.as(IdentifierPatternSyntax.self)
        {
            let name = plainName(identifier.identifier)
            guard crossesContinuation(name, rest: loop.body.statements) else {
                return ("__element", "var \(name)\(annotation) = __element\n")
            }
            body.boxed.insert(name)
            let type = loop.typeAnnotation.map { "<\($0.type.trimmedDescription)>" } ?? ""
            return ("__element", "let \(boxName(name)) = __FiberBox\(type)(__element)\n")
        }
        return ("__element", "let \(pattern.trimmedDescription)\(annotation) = __element\n")
    }
}
