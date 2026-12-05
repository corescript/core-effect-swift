import SwiftSyntax

/// One case of a lowered `switch`, or one `catch` clause of a lowered `do`.
struct MatchArm {
    /// What the arm runs when it matches.
    enum Body {
        /// The arm's statements, and the names its patterns bind for them.
        case statements(CodeBlockItemListSyntax, names: [String])
        /// Lowered code, such as the default arm that fails with an error no clause catches.
        case code(String)
    }

    /// `case …:` or `default:` as rendered for the generated `switch`, guards included.
    let label: String
    /// The arm's patterns and their guards; empty for `default:`.
    let items: [(pattern: PatternSyntax, whereClause: WhereClauseSyntax?)]
    let body: Body
}

/// A `switch` whose case guards contain `#yield` runs in two parts. The cases up to the first
/// such guard match as written, that case without its guard; when its pattern matches, its
/// guard runs, and the case's body runs if the guard is `true`. When the pattern does not
/// match, or the guard is `false`, a second `switch` over the same subject matches the rest of
/// the cases, each in turn. Every pattern is tried in order, and a guard runs only when its
/// pattern matched, as in Swift.
///
/// The second `switch` repeats the earlier cases' unguarded patterns, so it is exhaustive when
/// the original is. They cannot match there, unless an expression pattern's `~=` answers
/// differently the second time it is asked; that case stops the program with a message saying
/// so.
extension BlockLowering {
    /// A `switch` over `subject`, a constant, with `arms` as its cases.
    func lowerArms(_ arms: [MatchArm], subject: String, _ context: LoweringContext) -> String {
        guard let index = arms.firstIndex(where: hasYieldingGuard) else {
            let cases = arms.map { "\($0.label)\n\(lowerArmBody($0, context))" }
            return "switch \(subject) {\n\(cases.joined(separator: "\n"))\n}"
        }
        let arm = arms[index]
        guard arm.items.count == 1, let item = arm.items.first, let whereClause = item.whereClause
        else {
            for whereClause in arm.items.compactMap(\.whereClause) {
                log.report(.yieldInGuardOfSeveralPatterns, at: whereClause)
            }
            return ""
        }
        let rest = arms[..<index].compactMap { unreachableArm($0, context) } + arms[(index + 1)...]
        let join = makeJoinName("__cases")
        let declaration = joinDeclaration(join, lowerArms(rest, subject: subject, context))
        let armContext = context.shadowing(boundNames(in: item.pattern))
        let condition = lift(whereClause.condition, armContext)
        let guarded = """
            guard \(render(condition.node, armContext)) else {
            return \(join)()
            }
            \(lowerArmBody(arm, context))
            """
        let earlier = arms[..<index].map { "\($0.label)\n\(lowerArmBody($0, context))" }
        let matched = """
            case \(render(item.pattern, context)) where true:
            \(emitBinds(condition.yields, body: guarded, armContext))
            """
        let cases = earlier + [matched, "default:\nreturn \(join)()"]
        return declaration + "switch \(subject) {\n\(cases.joined(separator: "\n"))\n}"
    }

    private func lowerArmBody(_ arm: MatchArm, _ context: LoweringContext) -> String {
        switch arm.body {
        case .statements(let statements, let names):
            lower(Array(statements)[...], context.shadowing(names))
        case .code(let code):
            code
        }
    }

    func hasYieldingGuard(_ arm: MatchArm) -> Bool {
        arm.items.contains { item in
            item.whereClause.map { analysis.containsYield($0.condition) } ?? false
        }
    }

    /// An arm that came before the one with a yielding guard, as a case of the `switch` over the
    /// rest: its unguarded patterns, which match nothing there because they did not match
    /// before, keep the `switch` as exhaustive as the original; its guarded ones are left out.
    private func unreachableArm(_ arm: MatchArm, _ context: LoweringContext) -> MatchArm? {
        let items = arm.items.filter { $0.whereClause == nil }
        guard !items.isEmpty else {
            return nil
        }
        let names = items.flatMap { boundNames(in: $0.pattern) }
        let use = names.isEmpty ? "" : "_ = (\(names.joined(separator: ", ")))\n"
        let rendered = items.map { render(immutableBindings($0.pattern.trimmed), context) }
        return MatchArm(
            label: "case \(rendered.joined(separator: ", ")):",
            items: items,
            body: .code("\(use)fatalError(\"\(patternAnsweredDifferently)\")")
        )
    }
}

/// The message of the case a split `switch` traps in when an expression pattern that did not
/// match its subject matches it when asked again.
let patternAnsweredDifferently =
    "pattern '~=' answered differently when re-evaluated after a #yield guard"
