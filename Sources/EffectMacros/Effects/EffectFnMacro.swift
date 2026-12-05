public import SwiftSyntax
public import SwiftSyntaxMacros

/// `@EffectFn`, `@EffectFn("name")` and `@EffectFn(span: .none)`: makes a function's body the
/// body of the effect it returns.
///
/// The body becomes `return #effect(<name>) { <body> }`, or `#scopedEffect` for a function
/// returning a `ScopedEffect`, so the declared return type gives the block its success,
/// failure, and requirements. The name defaults to `Module::EnclosingTypes.function`. With
/// `span: .none` the block is unnamed and runs in no span, as Effect's `fnUntraced`.
///
/// The lowered block's closures escape, and Swift allows implicit `self` in an escaping
/// closure of a reference type, or one that mutates a value, only when it captures `self`. So
/// the body of an instance method of a class, actor or extension, or of a `mutating` method,
/// becomes `#__effectFnBody` (or `#__scopedEffectFnBody`) instead, whose closures capture
/// `[self]`, and may use `self` implicitly as the method's body could.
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
        let macroName = capturesSelf(function, in: context) ? macro.methodBody : macro.rawValue
        let argument = node.arguments?.as(LabeledExprListSyntax.self)?.first
        let opener: String
        if argument?.label?.text == "span" {
            opener = "#\(macroName)"
        } else {
            let site = MacroSite(of: function.funcKeyword, in: context)
            let name =
                argument?.expression.trimmedDescription
                ?? derivedIdentifier(plainName(function.name), at: site, in: context)
            opener = "#\(macroName)(\(name), fileID: \(site.fileID), line: \(site.line))"
        }
        let statements = body.statements.trimmedDescription
        return formattedItems(
            """
            return \(opener) {
            \(statements)
            }
            """
        )
    }
}

/// Whether the effect block of the body of `function` captures `self`.
///
/// It does for an instance method of a class, an actor, or an extension, whose type may be a
/// class, and for a `mutating` method. The other methods of a value type may use `self`
/// implicitly in an escaping closure.
private func capturesSelf(
    _ function: FunctionDeclSyntax,
    in context: some MacroExpansionContext
) -> Bool {
    let modifiers = Set(function.modifiers.map(\.name.tokenKind))
    if modifiers.contains(.keyword(.static)) || modifiers.contains(.keyword(.class)) {
        return false
    }
    let enclosing = context.lexicalContext.first { node in
        node.as(FunctionDeclSyntax.self)?.name.text != function.name.text
    }
    switch enclosing?.as(SyntaxEnum.self) {
    case .classDecl, .actorDecl, .extensionDecl: return true
    case .structDecl, .enumDecl: return modifiers.contains(.keyword(.mutating))
    default: return false
    }
}

/// The block macro a function's return type names.
private enum BlockMacro: String {
    /// `#effect`, for `Effect` and its aliases.
    case effect
    /// `#scopedEffect`, for `ScopedEffect`.
    case scopedEffect

    /// The macro for the body of a method whose block captures `self`.
    var methodBody: String {
        switch self {
        case .effect: "__effectFnBody"
        case .scopedEffect: "__scopedEffectFnBody"
        }
    }
}

private func blockMacro(returning type: TypeSyntax) -> BlockMacro? {
    let name: String
    if let identifier = type.as(IdentifierTypeSyntax.self) {
        name = identifier.name.text
    } else if let member = type.as(MemberTypeSyntax.self) {
        name = member.name.text
    } else {
        return nil
    }
    switch name {
    case "Effect", "PureEffect", "IOEffect": return .effect
    case "ScopedEffect": return .scopedEffect
    default: return nil
    }
}
