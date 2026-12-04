import SwiftSyntax

extension BlockLowering {
    /// Lowers the binding at `index` of `decl`, then its later bindings, then `rest`.
    ///
    /// A `var`, or a `let` initialized later, that the code after it uses from a continuation
    /// is lifted into a fiber-confined `__FiberBox`, because `@Sendable` continuations cannot
    /// capture a mutable variable.
    func lowerVariable(
        _ decl: VariableDeclSyntax,
        binding index: PatternBindingListSyntax.Index,
        rest: ArraySlice<CodeBlockItemSyntax>,
        _ context: LoweringContext
    ) -> String {
        guard index != decl.bindings.endIndex else {
            return lower(rest, context)
        }
        let binding = decl.bindings[index]
        let next = decl.bindings.index(after: index)
        let laterBindings = Array(decl.bindings[next...])
        let names = boundNames(in: binding.pattern)
        let lifted = binding.initializer.map { lift($0.value, context) }
        let isMutable =
            decl.bindingSpecifier.tokenKind == .keyword(.var)
            || (binding.initializer == nil && binding.accessorBlock == nil)
        let crossing =
            isMutable
            && names.contains { name in
                crossesContinuation(name, laterBindings: laterBindings, rest: rest)
            }
        var nextContext = context.shadowing(names)
        var finalParameter: String?
        var declaration: String?
        if !crossing, let parameter = yieldParameter(decl, binding) {
            finalParameter = parameter
        } else if crossing, let name = boxableName(decl, binding) {
            declaration = boxDeclaration(name, binding, lifted, context)
            nextContext.boxed.insert(name)
        } else {
            if crossing {
                log.report(.unsupportedVariable, at: binding)
            }
            declaration = renderBinding(decl, binding, lifted, context)
        }
        let continuation = lowerVariable(decl, binding: next, rest: rest, nextContext)
        let body = declaration.map { $0 + "\n" + continuation } ?? continuation
        return emitBinds(lifted?.yields ?? [], finalParameter: finalParameter, body: body, context)
    }

    /// Whether a continuation the lowering creates after a declaration uses `name`.
    ///
    /// Statements before the first one that creates a continuation run before it, and so does
    /// the argument of the first `#yield` such a statement runs before itself.
    func crossesContinuation(
        _ name: String,
        laterBindings: [PatternBindingSyntax] = [],
        rest: some Collection<CodeBlockItemSyntax>
    ) -> Bool {
        let initializers = laterBindings.compactMap(\.initializer)
        if initializers.contains(where: { analysis.containsYield($0) }) {
            return references(name, in: initializers) || references(name, in: rest)
        }
        let items = Array(rest)
        guard let first = items.firstIndex(where: { analysis.createsClosures($0) }) else {
            return false
        }
        if references(name, in: items[(first + 1)...]) {
            return true
        }
        let runsFirst = headExpression(of: items[first]).flatMap(firstYieldArgument)
        return references(name, in: [items[first]], excluding: runsFirst?.range)
    }

    /// The parameter a continuation binds for `let name = #yield(…)`, which needs no
    /// declaration of its own.
    private func yieldParameter(
        _ decl: VariableDeclSyntax,
        _ binding: PatternBindingSyntax
    ) -> String? {
        guard decl.bindingSpecifier.tokenKind == .keyword(.let), decl.attributes.isEmpty,
            decl.modifiers.isEmpty, binding.typeAnnotation == nil,
            let value = binding.initializer?.value, yieldArgument(of: value) != nil,
            binding.pattern.is(IdentifierPatternSyntax.self)
                || binding.pattern.is(WildcardPatternSyntax.self)
        else {
            return nil
        }
        return binding.pattern.trimmedDescription
    }

    /// The variable `binding` declares, when it can live in a box: a plain `var name`.
    private func boxableName(
        _ decl: VariableDeclSyntax,
        _ binding: PatternBindingSyntax
    ) -> String? {
        guard decl.attributes.isEmpty, !decl.modifiers.contains(where: { $0.name.text == "lazy" }),
            binding.accessorBlock == nil,
            let pattern = binding.pattern.as(IdentifierPatternSyntax.self)
        else {
            return nil
        }
        return plainName(pattern.identifier)
    }

    private func boxDeclaration(
        _ name: String,
        _ binding: PatternBindingSyntax,
        _ lifted: LiftedNode?,
        _ context: LoweringContext
    ) -> String {
        let type = binding.typeAnnotation.map { "<\($0.type.trimmedDescription)>" } ?? ""
        let initial = lifted.map { render($0.node, context) } ?? ""
        return "let \(boxName(name)) = __FiberBox\(type)(\(initial))"
    }

    private func renderBinding(
        _ decl: VariableDeclSyntax,
        _ binding: PatternBindingSyntax,
        _ lifted: LiftedNode?,
        _ context: LoweringContext
    ) -> String {
        var single = binding.with(\.trailingComma, nil)
        if let lifted, let value = lifted.node.as(ExprSyntax.self) {
            single.initializer = single.initializer?.with(\.value, value)
        }
        let prefix = [
            decl.attributes.trimmedDescription,
            decl.modifiers.trimmedDescription,
            decl.bindingSpecifier.text,
        ]
        let words = prefix.filter { !$0.isEmpty } + [render(single, context)]
        return words.joined(separator: " ")
    }

    /// Reports each name a pattern binds with `var` that a continuation after it would use.
    func checkPatternVariables(
        _ node: some SyntaxProtocol,
        usedIn scope: some Collection<CodeBlockItemSyntax>
    ) {
        for binding in variableBindings(in: node) {
            for name in boundNames(in: binding)
            where crossesContinuation(name, rest: scope) {
                log.report(.patternVariableAcrossYield(name), at: binding)
            }
        }
    }

    /// Reports each variable a case pattern binds with `var` that the continuation after the
    /// `#yield` in its guard uses: the rest of the guard, or the case's statements.
    func checkGuardedPatternVariables(
        _ items: [(pattern: PatternSyntax, whereClause: WhereClauseSyntax?)],
        usedIn statements: some Collection<CodeBlockItemSyntax>
    ) {
        for item in items {
            guard let condition = item.whereClause?.condition, analysis.containsYield(condition)
            else {
                continue
            }
            let runsFirst = firstYieldArgument(in: Syntax(condition))?.range
            for binding in variableBindings(in: item.pattern) {
                for name in boundNames(in: binding)
                where !crossesContinuation(name, rest: statements)
                    && (references(name, in: statements)
                        || references(name, in: [condition], excluding: runsFirst))
                {
                    log.report(.patternVariableAcrossYield(name), at: binding)
                }
            }
        }
    }
}

/// The part of a statement the lowering evaluates before the statement itself: all of a simple
/// statement, the first condition of an `if` or `guard`, the subject of a `switch`, and the
/// sequence of a `for` loop.
private func headExpression(of item: CodeBlockItemSyntax) -> Syntax? {
    let node = Statement(item).node
    switch node.as(SyntaxEnum.self) {
    case .ifExpr(let expression): return expression.conditions.first.map(Syntax.init)
    case .guardStmt(let statement): return statement.conditions.first.map(Syntax.init)
    case .switchExpr(let expression): return Syntax(expression.subject)
    case .forStmt(let loop): return Syntax(loop.sequence)
    case .variableDecl, .returnStmt, .throwStmt: return node
    default: return node.is(ExprSyntax.self) || yieldArgument(of: node) != nil ? node : nil
    }
}

/// The argument of the `#yield` in `node` that runs first: the innermost of the leftmost.
func firstYieldArgument(in node: Syntax) -> ExprSyntax? {
    let finder = FirstYieldFinder()
    finder.walk(node)
    return finder.argument
}

private final class FirstYieldFinder: BlockVisitor {
    var argument: ExprSyntax?

    override func visitPost(_ node: MacroExpansionExprSyntax) {
        if argument == nil {
            argument = yieldArgument(of: node)
        }
    }

    override func visitPost(_ node: MacroExpansionDeclSyntax) {
        if argument == nil {
            argument = yieldArgument(of: node)
        }
    }
}

/// The patterns in `node` that bind with `var`.
func variableBindings(in node: some SyntaxProtocol) -> [Syntax] {
    let finder = VariableBindingFinder()
    finder.walk(node)
    return finder.bindings
}

private final class VariableBindingFinder: SyntaxVisitor {
    var bindings: [Syntax] = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: OptionalBindingConditionSyntax) -> SyntaxVisitorContinueKind {
        if node.bindingSpecifier.tokenKind == .keyword(.var) {
            bindings.append(Syntax(node.pattern))
        }
        return .skipChildren
    }

    override func visit(_ node: ValueBindingPatternSyntax) -> SyntaxVisitorContinueKind {
        if node.bindingSpecifier.tokenKind == .keyword(.var) {
            bindings.append(Syntax(node.pattern))
        }
        return .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }
}
