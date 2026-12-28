import SwiftSyntax
import SwiftSyntaxMacros

/// Where a macro is used: the source location it records and the names it derives from it.
struct MacroSite {
    /// The `#fileID` of the use, as a string literal expression.
    let fileID: String
    /// The line of the use, as an integer literal expression.
    let line: String
    /// The module the use is in, read from its file ID.
    let moduleName: String

    init(of node: some SyntaxProtocol, in context: some MacroExpansionContext) {
        let location = context.location(of: node, at: .afterLeadingTrivia, filePathMode: .fileID)
        let file = location?.file.as(StringLiteralExprSyntax.self)?.segments
            .compactMap { $0.as(StringSegmentSyntax.self)?.content.text }
            .joined()
        fileID = location.map { $0.file.trimmedDescription } ?? "#fileID"
        line = location.map { $0.line.trimmedDescription } ?? "#line"
        moduleName = file.flatMap { $0.split(separator: "/").first.map(String.init) } ?? "main"
    }
}

/// The names of the types enclosing a macro use, outermost first, such as `["Shop", "Cart"]`.
func enclosingTypeNames(in context: some MacroExpansionContext) -> [String] {
    context.lexicalContext.reversed().compactMap { node in
        switch node.as(SyntaxEnum.self) {
        case .structDecl(let decl): decl.name.text
        case .classDecl(let decl): decl.name.text
        case .enumDecl(let decl): decl.name.text
        case .actorDecl(let decl): decl.name.text
        case .protocolDecl(let decl): decl.name.text
        case .extensionDecl(let decl): decl.extendedType.trimmedDescription
        default: nil
        }
    }
}

/// Whether a macro use is inside a generic function or type, or a protocol, where Swift does
/// not allow the local types some expansions declare.
func isInGenericContext(_ context: some MacroExpansionContext) -> Bool {
    context.lexicalContext.contains { node in
        switch node.as(SyntaxEnum.self) {
        case .functionDecl(let decl): decl.genericParameterClause != nil
        case .initializerDecl(let decl): decl.genericParameterClause != nil
        case .subscriptDecl(let decl): decl.genericParameterClause != nil
        case .structDecl(let decl): decl.genericParameterClause != nil
        case .classDecl(let decl): decl.genericParameterClause != nil
        case .enumDecl(let decl): decl.genericParameterClause != nil
        case .actorDecl(let decl): decl.genericParameterClause != nil
        case .protocolDecl: true
        default: false
        }
    }
}

/// `"Module::Outer.Inner.name"`, the identifier `@EffectFn` and `@Service` derive for a
/// declaration, as a string literal expression.
func derivedIdentifier(
    _ name: String,
    at site: MacroSite,
    in context: some MacroExpansionContext
) -> String {
    let qualified = (enclosingTypeNames(in: context) + [name]).joined(separator: ".")
    return "\"\(site.moduleName)::\(qualified)\""
}

/// The source text of an identifier token, without the backticks that escape a keyword.
func plainName(_ token: TokenSyntax) -> String {
    token.identifier?.name ?? token.text
}

/// The type a metatype expression such as `(any ProvidesA & ProvidesB).self` names, as written
/// before `.self`.
func metatypeOperand(_ expression: ExprSyntax) -> String? {
    guard let access = expression.as(MemberAccessExprSyntax.self),
        access.declName.baseName.text == "self", let base = access.base
    else {
        return nil
    }
    return base.trimmedDescription
}
