public import SwiftSyntax
public import SwiftSyntaxMacros

/// `#provideService(P.self, value, to: effect, remaining: (any ProvidesX).self)`: provides one
/// service to an effect, leaving the requirements in `remaining:`.
///
/// The expansion's proof builds the effect's requirements from the witness `Effect` supplies for
/// the provided service and from the remaining requirements, so an effect requiring anything
/// else does not compile.
public struct ProvideServiceMacro: ExpressionMacro {
    /// The expansion is formatted already, with the line breaks that keep it readable.
    public static var formatMode: FormatMode { .disabled }

    /// The effect with the service provided.
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard !isInGenericContext(context) else {
            throw diagnosticsError(.genericContext("provideService"), at: node)
        }
        let arguments = Array(node.arguments)
        guard arguments.count >= 3, let serviceType = metatypeOperand(arguments[0].expression),
            let service = ServiceName(service: serviceType)
        else {
            throw diagnosticsError(
                .serviceType,
                at: arguments.first.map(Syntax.init) ?? Syntax(node)
            )
        }
        let remaining = try remainingRequirements(arguments.first { $0.label?.text == "remaining" })
        let services = [service] + remaining.services
        if let repeated = duplicate(in: services) {
            throw diagnosticsError(.duplicateService(repeated.name), at: node)
        }
        let proof = witnessInitialization(of: "__ProvidedRequirements", services: services) {
            $0 == service ? "witness" : "remaining.\($0.witness)"
        }
        let value = arguments[1].expression.trimmedDescription
        let effect = arguments.first { $0.label?.text == "to" }?.expression.trimmedDescription ?? ""
        return formattedExpression(
            """
            {
            \(witnessStruct(named: "__ProvidedRequirements", services: services))
            return Effect.__provideService(\(service.key).self, \(value), to: \(effect)) { \
            (witness: ServiceWitness<\(service.key)>, remaining: \(remaining.type)) in
            \(proof)
            }
            }()
            """
        )
    }
}

/// `#provide(layer, to: effect)` provides every requirement of `effect` from `layer`;
/// `#provide(layer, as: (any ProvidesA).self, to: effect, remaining: (any ProvidesX).self)`
/// provides the services in `as:` from it and leaves those in `remaining:`.
///
/// A partial provision names the services the layer provides because the macro cannot see the
/// layer's type: the proof builds the effect's requirements from the witnesses in the layer's
/// output for those services and from the remaining requirements, so a layer that lacks one, or
/// an effect requiring anything else, does not compile.
public struct ProvideMacro: ExpressionMacro {
    /// The expansion is formatted already, with the line breaks that keep it readable.
    public static var formatMode: FormatMode { .disabled }

    /// The effect with the layer provided.
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        let arguments = Array(node.arguments)
        let layer = arguments[0].expression.trimmedDescription
        let provided = arguments.first { $0.label?.text == "as" }
        let remainingArgument = arguments.first { $0.label?.text == "remaining" }
        guard let effect = arguments.first(where: { $0.label?.text == "to" })?.expression else {
            throw diagnosticsError(.provideNeedsServices, at: node)
        }
        guard let provided else {
            if let remainingArgument {
                throw diagnosticsError(.provideNeedsServices, at: remainingArgument)
            }
            return formattedExpression(
                "Effect.__provide(\(layer), to: \(effect.trimmedDescription)) { $0 }"
            )
        }
        guard !isInGenericContext(context) else {
            throw diagnosticsError(.genericContext("provide"), at: node)
        }
        guard let composition = metatypeOperand(provided.expression),
            let providedServices = requirementServices(composition), !providedServices.isEmpty
        else {
            throw diagnosticsError(.mergedComposition, at: provided)
        }
        let remaining = try remainingRequirements(remainingArgument)
        let services = providedServices + remaining.services
        if let repeated = duplicate(in: services) {
            throw diagnosticsError(.duplicateService(repeated.name), at: node)
        }
        let proof = witnessInitialization(of: "__ProvidedRequirements", services: services) {
            providedServices.contains($0) ? "provided.\($0.witness)" : "remaining.\($0.witness)"
        }
        return formattedExpression(
            """
            {
            \(witnessStruct(named: "__ProvidedRequirements", services: services))
            return Effect.__provide(\(layer), to: \(effect.trimmedDescription), input: { $0 }) { \
            (provided, remaining: \(remaining.type)) in
            \(proof)
            }
            }()
            """
        )
    }
}

/// The requirements a `remaining:` argument leaves, `NoRequirements` when there is none.
private func remainingRequirements(
    _ argument: LabeledExprSyntax?
) throws -> (type: String, services: [ServiceName]) {
    guard let argument else {
        return ("NoRequirements", [])
    }
    guard let type = metatypeOperand(argument.expression),
        let services = requirementServices(type)
    else {
        throw diagnosticsError(.remainingComposition, at: argument)
    }
    return (type, services)
}
