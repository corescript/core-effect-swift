public import SwiftSyntax
public import SwiftSyntaxMacros

/// `@EffectFn` and `@EffectFn("name")`: makes a function's body the body of the effect it
/// returns.
///
/// The body becomes `return #effect(<name>) { <body> }`, or `#scopedEffect` for a function
/// returning a `ScopedEffect`, so the declared return type gives the block its success,
/// failure, and requirements. The name defaults to `Module::EnclosingTypes.function`.
public struct EffectFnMacro: BodyMacro {
    /// The function's new body.
    public static func expansion(
        of node: AttributeSyntax,
        providingBodyFor declaration: some DeclSyntaxProtocol & WithOptionalCodeBlockSyntax,
        in context: some MacroExpansionContext
    ) throws -> [CodeBlockItemSyntax] {
        guard let function = declaration.as(FunctionDeclSyntax.self) else {
            throw diagnosticsError(.effectFnNotFunction, at: node)
        }
        guard let body = function.body else {
            throw diagnosticsError(.effectFnWithoutBody, at: function)
        }
        guard let returnType = function.signature.returnClause?.type,
            let macro = blockMacro(returning: returnType)
        else {
            let site = function.signature.returnClause.map(Syntax.init) ?? Syntax(function.name)
            throw diagnosticsError(.effectFnReturnType, at: site)
        }
        let site = MacroSite(of: function.funcKeyword, in: context)
        let explicitName = node.arguments?.as(LabeledExprListSyntax.self)?.first?.expression
        let name =
            explicitName?.trimmedDescription
            ?? derivedIdentifier(plainName(function.name), at: site, in: context)
        let statements = body.statements.trimmedDescription
        return formattedItems(
            """
            return #\(macro)(\(name), fileID: \(site.fileID), line: \(site.line)) {
            \(statements)
            }
            """
        )
    }
}

/// The block macro whose type a function's return type names: `effect` for `Effect` and its
/// aliases, `scopedEffect` for `ScopedEffect`.
private func blockMacro(returning type: TypeSyntax) -> String? {
    let name: String
    if let identifier = type.as(IdentifierTypeSyntax.self) {
        name = identifier.name.text
    } else if let member = type.as(MemberTypeSyntax.self) {
        name = member.name.text
    } else {
        return nil
    }
    switch name {
    case "Effect", "PureEffect", "IOEffect": return "effect"
    case "ScopedEffect": return "scopedEffect"
    default: return nil
    }
}
