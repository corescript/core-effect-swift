import SwiftBasicFormat
import SwiftSyntax
import SwiftSyntaxBuilder

/// Removes the indentation code had where it was written.
///
/// The generated code the code is spliced into is then indented as a whole. Multi-line string
/// literals keep their indentation, which is part of their value.
private final class IndentationRemover: SyntaxRewriter {
    override func visit(_ token: TokenSyntax) -> TokenSyntax {
        guard token.leadingTrivia.contains(where: \.isNewline), !isInMultilineString(token) else {
            return token
        }
        var pieces: [TriviaPiece] = []
        var afterNewline = false
        for piece in token.leadingTrivia {
            switch piece {
            case .spaces, .tabs:
                if afterNewline {
                    continue
                }
            default:
                break
            }
            afterNewline = piece.isNewline
            pieces.append(piece)
        }
        return token.with(\.leadingTrivia, Trivia(pieces: pieces))
    }

    private func isInMultilineString(_ token: TokenSyntax) -> Bool {
        var node = token.parent
        while let current = node {
            if let literal = current.as(StringLiteralExprSyntax.self) {
                return literal.openingQuote.tokenKind == .multilineStringQuote
            }
            node = current.parent
        }
        return false
    }
}

/// Indents generated code by its nesting, keeping the line breaks the generator chose: the
/// default format puts every closure on lines of its own, which spreads `{ $0 }` over three.
private final class ExpansionFormat: BasicFormat {
    init() {
        super.init(indentationWidth: .spaces(4))
    }

    override func requiresNewline(between first: TokenSyntax?, and second: TokenSyntax?) -> Bool {
        false
    }
}

/// Parses generated code and indents it uniformly.
func formattedExpression(_ code: String) -> ExprSyntax {
    let expression = ExprSyntax("\(raw: code)")
    let flat = IndentationRemover().rewrite(expression)
    return flat.formatted(using: ExpansionFormat()).cast(ExprSyntax.self)
}

/// Parses generated statements and indents them uniformly.
func formattedItems(_ code: String) -> [CodeBlockItemSyntax] {
    let items = CodeBlockItemListSyntax("\(raw: code)")
    let flat = IndentationRemover().rewrite(items)
    return Array(flat.formatted(using: ExpansionFormat()).cast(CodeBlockItemListSyntax.self))
}

/// Parses a generated declaration and indents it uniformly.
func formattedDecl(_ code: String) -> DeclSyntax {
    let decl = DeclSyntax("\(raw: code)")
    return IndentationRemover().rewrite(decl).formatted(using: ExpansionFormat()).cast(
        DeclSyntax.self
    )
}
