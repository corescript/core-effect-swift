public import SwiftSyntax
public import SwiftSyntaxMacros

/// `#effect { … }`, `#scoped { … }`, and `#scopedEffect { … }`: lowers a block of sequential
/// code using `#yield` into a chain of continuations over a typed `__scope`.
///
/// The expansion is a call to `Effect.__gen`, `Effect.__scopedGen`, or `ScopedEffect.__gen`
/// whose closure receives the scope. Each continuation returns the block's own effect type, so
/// the Swift compiler checks the success, failure, and requirements of every step against the
/// type the block was given.
public struct EffectGenMacro: ExpressionMacro {
    /// The expansion is formatted already, with the line breaks that keep it readable.
    public static var formatMode: FormatMode { .disabled }

    /// Lowers the block, or reports what in it cannot be lowered.
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        var log = DiagnosticLog()
        let call = lowerEffectBlock(node, isNested: false, in: context, log: &log)
        try log.throwIfAny()
        return formattedExpression(call ?? "")
    }
}

/// The `__gen` call an effect block lowers to, or `nil` when it has no body.
///
/// Swift rejects a macro whose expansion uses the same macro, so a block lowers the blocks
/// nested in it itself. A nested block has no macro declaration to give it a type, so
/// `__nestedBlock` does: its success type from the body as written, and the failure and
/// requirements it names, or the enclosing block's for those it does not.
func lowerEffectBlock(
    _ node: some FreestandingMacroExpansionSyntax,
    isNested: Bool,
    in context: some MacroExpansionContext,
    log: inout DiagnosticLog
) -> String? {
    guard let body = blockBody(of: node) else {
        log.report(.missingBody, at: node)
        return nil
    }
    let arguments = node.arguments.filter { $0.expression.id != body.id }
    func argument(_ label: String) -> String? {
        arguments.first { $0.label?.text == label }?.expression.trimmedDescription
    }
    let name = arguments.first { $0.label == nil }?.expression.trimmedDescription ?? "nil"
    let site = MacroSite(of: node, in: context)
    let lowering = BlockLowering { nested, log in
        lowerEffectBlock(nested, isNested: true, in: context, log: &log)
    }
    let code = lowering.lowerBody(body.statements)
    log.append(lowering.log)
    let builder =
        switch node.macroName.text {
        case "scoped": "Effect.__scopedGen"
        case "scopedEffect": "ScopedEffect.__gen"
        default: "Effect.__gen"
        }
    let fileID = argument("fileID") ?? site.fileID
    let line = argument("line") ?? site.line
    let capture = body.signature?.capture.map { "\($0.trimmedDescription) " } ?? ""
    let call = """
        \(builder)(name: \(name), fileID: \(fileID), line: \(line)) { \(capture)__scope in
        \(code)
        }
        """
    guard isNested else { return call }
    let failure = argument("failing") ?? "__scope.failureType"
    let requirements = argument("requiring") ?? "__scope.requirementsType"
    return """
        __nestedBlock(success: \(successWitness(of: body)), failing: \(failure), \
        requiring: \(requirements), \(call))
        """
}
