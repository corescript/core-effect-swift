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
        let subject = lift(expression.subject, context)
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
        var cases: [String] = []
        for element in expression.cases {
            guard let switchCase = element.as(SwitchCaseSyntax.self) else {
                log.report(.ifConfigInBlock, at: element)
                continue
            }
            let names = boundNames(in: switchCase.label)
            checkPatternVariables(switchCase.label, usedIn: switchCase.statements)
            let body = lower(Array(switchCase.statements)[...], caseContext.shadowing(names))
            let caseLabel = render(switchCase.with(\.statements, []), context)
            cases.append("\(caseLabel)\n\(body)")
        }
        let code = "switch \(render(subject.node, context)) {\n\(cases.joined(separator: "\n"))\n}"
        return emitBinds(subject.yields, body: prefix + code, context)
    }
}
