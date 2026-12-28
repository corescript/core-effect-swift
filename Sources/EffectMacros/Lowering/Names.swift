import SwiftSyntax

/// Collects the names a pattern, condition, or declaration binds, without entering closures.
private final class BindingCollector: SyntaxVisitor {
    var names: [String] = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        names.append(plainName(node.identifier))
        return .skipChildren
    }

    override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }

    override func visit(_ node: InitializerClauseSyntax) -> SyntaxVisitorContinueKind {
        .skipChildren
    }
}

/// The names `node` binds: the identifiers of its patterns, outside initializers and closures.
func boundNames(in node: some SyntaxProtocol) -> [String] {
    let collector = BindingCollector()
    collector.walk(node)
    return collector.names
}

/// The names a statement declares for the statements after it in the same block.
func declaredNames(by item: CodeBlockItemSyntax) -> [String] {
    let node = Statement(item).node
    switch node.as(SyntaxEnum.self) {
    case .variableDecl(let decl):
        return decl.bindings.flatMap { boundNames(in: $0.pattern) }
    case .guardStmt(let statement):
        return boundNames(in: statement.conditions)
    case .functionDecl(let decl):
        return [plainName(decl.name)]
    case .structDecl(let decl):
        return [plainName(decl.name)]
    case .classDecl(let decl):
        return [plainName(decl.name)]
    case .enumDecl(let decl):
        return [plainName(decl.name)]
    case .actorDecl(let decl):
        return [plainName(decl.name)]
    case .typeAliasDecl(let decl):
        return [plainName(decl.name)]
    default:
        return []
    }
}

/// Finds a use of one name as a value, including in `if let name` shorthand and capture lists.
private final class ReferenceFinder: SyntaxVisitor {
    let name: String
    let excluded: Range<AbsolutePosition>?
    var found = false

    init(_ name: String, excluding excluded: Range<AbsolutePosition>?) {
        self.name = name
        self.excluded = excluded
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: DeclReferenceExprSyntax) -> SyntaxVisitorContinueKind {
        let isExcluded = excluded?.contains(node.position) ?? false
        if !isExcluded && (node.baseName.text == name || node.baseName.identifier?.name == name) {
            found = found || node.parent?.as(MemberAccessExprSyntax.self)?.declName != node
        }
        return .skipChildren
    }

    override func visit(_ node: OptionalBindingConditionSyntax) -> SyntaxVisitorContinueKind {
        if node.initializer == nil, boundNames(in: node.pattern) == [name] {
            found = true
        }
        return .visitChildren
    }

    override func visit(_ node: ClosureCaptureSyntax) -> SyntaxVisitorContinueKind {
        if node.initializer == nil, plainName(node.name) == name {
            found = true
        }
        return .visitChildren
    }
}

/// Whether any of `nodes` uses `name` as a value, outside the `excluded` range.
func references(
    _ name: String,
    in nodes: some Sequence<some SyntaxProtocol>,
    excluding excluded: Range<AbsolutePosition>? = nil
) -> Bool {
    let finder = ReferenceFinder(name, excluding: excluded)
    for node in nodes {
        finder.walk(node)
        if finder.found {
            return true
        }
    }
    return false
}

/// Collects every name the block declares anywhere, including in nested closures and functions,
/// so that an assignment to any other name is an assignment to something outside the block.
final class LocalNameCollector: SyntaxVisitor {
    var names: Set<String> = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: IdentifierPatternSyntax) -> SyntaxVisitorContinueKind {
        names.insert(plainName(node.identifier))
        return .visitChildren
    }

    override func visit(_ node: ClosureShorthandParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert(plainName(node.name))
        return .visitChildren
    }

    override func visit(_ node: ClosureParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert(plainName(node.secondName ?? node.firstName))
        return .visitChildren
    }

    override func visit(_ node: FunctionParameterSyntax) -> SyntaxVisitorContinueKind {
        names.insert(plainName(node.secondName ?? node.firstName))
        return .visitChildren
    }

    override func visit(_ node: CatchClauseSyntax) -> SyntaxVisitorContinueKind {
        if node.catchItems.isEmpty || node.catchItems.contains(where: { $0.pattern == nil }) {
            names.insert("error")
        }
        return .visitChildren
    }
}

/// `pattern` with its `var` bindings made `let`.
func immutableBindings(_ pattern: some SyntaxProtocol) -> Syntax {
    LetBindings(viewMode: .sourceAccurate).rewrite(pattern)
}

private final class LetBindings: SyntaxRewriter {
    override func visit(_ node: ValueBindingPatternSyntax) -> PatternSyntax {
        let specifier = node.bindingSpecifier
        guard specifier.tokenKind == .keyword(.var) else {
            return super.visit(node)
        }
        let letKeyword = TokenSyntax.keyword(.let).with(\.trailingTrivia, specifier.trailingTrivia)
        return super.visit(node.with(\.bindingSpecifier, letKeyword))
    }
}
