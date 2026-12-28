import SwiftDiagnostics
import SwiftSyntax

/// An error one of the effect macros reports at a node of the code it expands.
struct EffectMacroMessage: DiagnosticMessage {
    let message: String
    let diagnosticID: MessageID
    let severity = DiagnosticSeverity.error

    init(_ id: String, _ message: String) {
        self.message = message
        diagnosticID = MessageID(domain: "EffectMacros", id: id)
    }
}

/// The diagnostics one expansion collects before deciding whether it can expand at all.
struct DiagnosticLog {
    private(set) var diagnostics: [Diagnostic] = []

    var isEmpty: Bool { diagnostics.isEmpty }

    mutating func report(_ message: EffectMacroMessage, at node: some SyntaxProtocol) {
        diagnostics.append(Diagnostic(node: Syntax(node), message: message))
    }

    mutating func append(_ other: DiagnosticLog) {
        diagnostics += other.diagnostics
    }

    /// Throws every collected diagnostic, so the compiler reports each at its own node and leaves
    /// the macro unexpanded instead of type-checking a lowering that is known to be wrong.
    func throwIfAny() throws {
        if !diagnostics.isEmpty {
            throw DiagnosticsError(diagnostics: diagnostics)
        }
    }
}

/// The error that reports a single diagnostic at `node`.
func diagnosticsError(
    _ message: EffectMacroMessage,
    at node: some SyntaxProtocol
) -> DiagnosticsError {
    DiagnosticsError(diagnostics: [Diagnostic(node: Syntax(node), message: message)])
}
