public import SwiftSyntax
import SwiftSyntaxBuilder
public import SwiftSyntaxMacros

/// `@Layer` on `struct AppLayer: ProvidesCartStore, ProvidesLogger {}`: a named layer output
/// providing those services, built only from one layer per service.
///
/// It adds a witness property per service, a private initializer, and
/// `static func make(_ cartStore: Layer<any ProvidesCartStore, Failure, In>, _ logger: …)
/// -> Layer<AppLayer, Failure, In>`, whose merge proof builds the struct from the witnesses of
/// the layers' outputs. Since only a layer's output carries a witness, omitting a layer or
/// passing the layer of another service does not compile.
public struct LayerMacro: MemberMacro {
    /// The witness properties, the initializer, and `make`.
    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let decl = declaration.as(StructDeclSyntax.self) else {
            throw diagnosticsError(.layerDeclaration, at: node)
        }
        guard decl.genericParameterClause == nil else {
            throw diagnosticsError(.genericLayer, at: decl.name)
        }
        let inherited = decl.inheritanceClause?.inheritedTypes ?? []
        let services = inherited.compactMap { ServiceName(requirement: $0.type.trimmedDescription) }
        guard !services.isEmpty else {
            throw diagnosticsError(.layerWithoutServices, at: decl.name)
        }
        if let repeated = duplicate(in: services) {
            throw diagnosticsError(.duplicateService(repeated.name), at: decl.name)
        }
        let access = memberAccess(of: decl)
        let type = plainName(decl.name)
        let parameters = parameterNames(for: services)
        let fields = services.map { "\(access)let \($0.witness): ServiceWitness<\($0.key)>" }
        let initializer = """
            private init(\(services.map { "\($0.witness): ServiceWitness<\($0.key)>" }
                .joined(separator: ", "))) {
            \(services.map { "self.\($0.witness) = \($0.witness)" }.joined(separator: "\n"))
            }
            """
        let layerParameters = zip(services, parameters).map { service, parameter in
            "_ \(parameter): Layer<any \(service.requirement), Failure, In>"
        }
        let witnesses = Dictionary(uniqueKeysWithValues: zip(services, parameters))
        let proof = witnessInitialization(of: type, services: services) { service in
            "\(witnesses[service]!).\(service.witness)"
        }
        let layers = parameters.joined(separator: ", ")
        let make = """
            \(access)static func make<Failure: Error, In>(
            \(layerParameters.joined(separator: ",\n"))
            ) -> Layer<\(type), Failure, In> {
            Layer.__merge(\(layers)) { \(layers) in
            \(proof)
            }
            }
            """
        return (fields + [initializer, make]).map { DeclSyntax("\(raw: $0)") }
    }
}

/// `cartStore` for `CartStore` and `httpClient` for `HTTPClient`, escaped when a keyword.
private func parameterNames(for services: [ServiceName]) -> [String] {
    services.map { service in
        let name = service.name
        let upper = name.prefix { $0.isUppercase }
        let lowered: String
        if upper.count > 1 && upper.count < name.count {
            lowered = upper.dropLast().lowercased() + name.dropFirst(upper.count - 1)
        } else {
            lowered = upper.lowercased() + name.dropFirst(upper.count)
        }
        return swiftKeywords.contains(lowered) ? "`\(lowered)`" : lowered
    }
}

private let swiftKeywords: Set<String> = [
    "as", "break", "case", "catch", "class", "continue", "default", "defer", "do", "else", "enum",
    "extension", "fallthrough", "false", "for", "func", "guard", "if", "import", "in", "init",
    "inout", "internal", "is", "let", "nil", "operator", "private", "protocol", "public",
    "repeat", "rethrows", "return", "self", "static", "struct", "subscript", "super", "switch",
    "throw", "throws", "true", "try", "typealias", "var", "where", "while",
]
