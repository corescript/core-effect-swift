public import SwiftSyntax
public import SwiftSyntaxMacros

/// `#mergeLayers(as: (any ProvidesA & ProvidesB).self, layerA, layerB)`: merges layers into one
/// whose output is the composition in `as:`.
///
/// The protocols in `as:` map to the layers by position: the first protocol's witness comes from
/// the first layer's output, and so on, one layer per protocol. The expansion declares a local
/// struct conforming to every protocol and builds it, in the merge proof, from those witnesses,
/// so a layer that does not provide its protocol's service does not compile.
public struct MergeLayersMacro: ExpressionMacro {
    /// The expansion is formatted already, with the line breaks that keep it readable.
    public static var formatMode: FormatMode { .disabled }

    /// The merged layer.
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard !isInGenericContext(context) else {
            throw diagnosticsError(.genericContext("mergeLayers"), at: node)
        }
        guard let merged = node.arguments.first, merged.label?.text == "as",
            let composition = metatypeOperand(merged.expression),
            let services = requirementServices(composition), !services.isEmpty
        else {
            throw diagnosticsError(
                .mergedComposition,
                at: node.arguments.first.map(Syntax.init) ?? Syntax(node)
            )
        }
        if let repeated = duplicate(in: services) {
            throw diagnosticsError(.duplicateService(repeated.name), at: merged.expression)
        }
        let layers = node.arguments.dropFirst().map(\.expression)
        guard layers.count == services.count else {
            let message = EffectMacroMessage.layerCount(
                expected: services.count,
                found: layers.count
            )
            throw diagnosticsError(message, at: node)
        }
        let parameters = services.indices.map { "__layer\($0)" }
        let sources = Dictionary(uniqueKeysWithValues: zip(services, parameters))
        let proof = witnessInitialization(of: "__MergedLayer", services: services) { service in
            "\(sources[service]!).\(service.witness)"
        }
        let arguments = layers.map(\.trimmedDescription).joined(separator: ", ")
        return formattedExpression(
            """
            {
            \(witnessStruct(named: "__MergedLayer", services: services))
            return Layer.__merge(\(arguments)) { (\(parameters.joined(separator: ", "))) -> \
            \(composition) in
            \(proof)
            }
            }()
            """
        )
    }
}
