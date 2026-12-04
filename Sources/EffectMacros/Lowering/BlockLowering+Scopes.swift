import SwiftSyntax

/// `do`/`catch` and `defer` run their statements as a region: a closure over a nested `__scope`
/// whose `Success` is `Enclosing?`, so the region ends with `nil` to continue after the
/// statement, or with the value a `return`, `break`, or `continue` carries out of it.
extension BlockLowering {
    func lowerDo(
        _ statement: DoStmtSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        guard !statement.catchClauses.isEmpty else {
            return lowerPlainDo(statement, label: label, rest: rest, context)
        }
        var region = context.entering(.region, tail: .code(succeedCode(".none")))
        if let label {
            let target = JumpTarget(
                label: label.text,
                kind: .region,
                frameIndex: region.innermostFrame,
                takesUnlabeledBreak: false
            )
            region = region.targeting(target)
        }
        let body = lower(Array(statement.body.statements)[...], region)
        let handler = lowerCatchClauses(statement.catchClauses, region.shadowing(["error"]))
        let failing = statement.throwsClause?.type.map {
            "(failing: \($0.trimmedDescription).self)"
        }
        return """
            return __scope.catch\(failing ?? "") \(closureHead("__scope"))
            \(body)
            } handler: \(closureHead("error, __scope"))
            \(handler)
            } then: \(closureHead())
            \(continuation(rest, context, after: statement))
            }
            """
    }

    /// The handler of a lowered `do`: the `catch` clauses as the cases of a `switch` over the
    /// error, which fails with any error no clause catches.
    private func lowerCatchClauses(
        _ clauses: CatchClauseListSyntax,
        _ context: LoweringContext
    ) -> String {
        if clauses.count == 1, let clause = clauses.first, clause.catchItems.isEmpty {
            return lower(Array(clause.body.statements)[...], context)
        }
        var arms: [MatchArm] = []
        var isExhaustive = false
        for clause in clauses {
            let names = clause.catchItems.flatMap { item in
                item.pattern.map { boundNames(in: $0) } ?? []
            }
            let body = MatchArm.Body.statements(clause.body.statements, names: names)
            if clause.catchItems.isEmpty {
                arms.append(MatchArm(label: "default:", items: [], body: body))
                isExhaustive = true
                break
            }
            let items = clause.catchItems.map { item in
                (
                    pattern: item.pattern ?? PatternSyntax(WildcardPatternSyntax()),
                    whereClause: item.whereClause
                )
            }
            checkGuardedPatternVariables(items, usedIn: clause.body.statements)
            let rendered = items.map { item in
                render(item.pattern, context)
                    + (item.whereClause.map { " " + render($0, context) } ?? "")
            }
            arms.append(
                MatchArm(
                    label: "case \(rendered.joined(separator: ", ")):",
                    items: items,
                    body: body
                )
            )
            if catchesEverything(clause) {
                isExhaustive = true
                break
            }
        }
        if !isExhaustive {
            arms.append(
                MatchArm(label: "default:", items: [], body: .code("return __scope.fail(error)"))
            )
        }
        return lowerArms(arms, subject: "error", context)
    }

    /// A `do` statement without `catch` clauses only scopes its declarations, so its body is a
    /// branch like an `if` statement's.
    private func lowerPlainDo(
        _ statement: DoStmtSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        var prefix = ""
        let tail: ListTail
        if rest.isEmpty {
            tail = context.tail
        } else if !mayFallThrough(statement.body.statements) && label == nil {
            tail = .unreachable
        } else {
            let name = makeJoinName()
            prefix = joinDeclaration(name, lower(rest, context))
            tail = .code("return \(name)()")
        }
        var block = context.ending(with: tail)
        if let label {
            block = block.targeting(blockTarget(label, tail, context))
        }
        return prefix + "do {\n\(lower(Array(statement.body.statements)[...], block))\n}"
    }

    /// Lowers a `defer` statement: the statements after it in its list run as a region the
    /// deferred statements finalize, whether the region succeeds, fails, or is interrupted.
    func lowerDefer(
        _ statement: DeferStmtSyntax,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let region = context.entering(.region, tail: .code(succeedCode(".none")))
        var cleanup = LoweringContext(tail: .code(succeedCode("()")))
        cleanup.boxed = context.boxed
        let then = mayFallThrough(rest) ? closureTailCode(context.tail) : "fatalError()"
        return """
            return __scope.ensuring \(closureHead("__scope"))
            \(lower(rest, region))
            } finalizer: \(closureHead("__scope"))
            \(lower(Array(statement.body.statements)[...], cleanup))
            } then: \(closureHead())
            \(then)
            }
            """
    }
}
