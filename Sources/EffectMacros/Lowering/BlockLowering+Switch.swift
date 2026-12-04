import SwiftSyntax

extension BlockLowering {
    /// Lowers a `switch` statement and the statements after it, which become a join
    /// continuation the cases call when they can reach them.
    func lowerSwitch(
        _ expression: SwitchExprSyntax,
        label: TokenSyntax?,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        let subjectNode = lift(expression.subject, context)
        var prefix = ""
        let tail: ListTail
        if rest.isEmpty {
            tail = context.tail
        } else if !switchMayFallOut(expression) && label == nil {
            tail = .unreachable
        } else {
            let name = makeJoinName()
            prefix = joinDeclaration(name, lower(rest, context.explicit()))
            tail = .code("return \(name)()")
        }
        let target = JumpTarget(
            label: label?.text,
            kind: .block(breakCode: tailCode(tail)),
            frameIndex: context.innermostFrame,
            takesUnlabeledBreak: true
        )
        let caseContext = context.ending(with: tail).targeting(target)
        var arms: [MatchArm] = []
        for element in expression.cases {
            guard let switchCase = element.as(SwitchCaseSyntax.self) else {
                log.report(.ifConfigInBlock, at: element)
                continue
            }
            let items = switchCase.label.as(SwitchCaseLabelSyntax.self)?.caseItems.map { item in
                (pattern: item.pattern, whereClause: item.whereClause)
            }
            checkPatternVariables(switchCase.label, usedIn: switchCase.statements)
            checkGuardedPatternVariables(items ?? [], usedIn: switchCase.statements)
            arms.append(
                MatchArm(
                    label: render(switchCase.with(\.statements, []), context),
                    items: items ?? [],
                    body: .statements(
                        switchCase.statements,
                        names: boundNames(in: switchCase.label)
                    )
                )
            )
        }
        var subject = render(subjectNode.node, context)
        if arms.contains(where: hasYieldingGuard), !subject.allSatisfy(isNameCharacter) {
            let name = makeJoinName("__subject")
            prefix += "let \(name) = \(subject)\n"
            subject = name
        }
        let code = lowerArms(arms, subject: subject, caseContext)
        return emitBinds(subjectNode.yields, body: prefix + code, context)
    }
}

/// Whether `character` can be part of a name, so a subject made of them is evaluated once
/// however many `switch` statements match it.
private func isNameCharacter(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_"
}
