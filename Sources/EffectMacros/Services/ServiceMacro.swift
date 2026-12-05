public import SwiftSyntax
public import SwiftSyntaxMacros

/// `@Service` and `@Service("id")`: makes a protocol or a struct a service.
///
/// On a protocol `P` it adds the requirement protocol `ProvidesP`, the key `PService`, the
/// `__resolveYield` overload that lets `#yield(P.self)` read the service, and `asLayer()` and
/// `layer(_:)` for conforming types. On a struct `S` it adds `ProvidesS`, makes `S` its own key
/// (`SService` names it too), and adds the same layer helpers. A bare `@Service` identifies the
/// service as `"Module::TypeName"`.
public struct ServiceMacro: PeerMacro, ExtensionMacro {
    /// The expansion is formatted already, with the line breaks that keep it readable.
    public static var formatMode: FormatMode { .disabled }

    /// The requirement protocol, the key, and for a protocol the `__resolveYield` overload.
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let service = try ServiceDeclaration(node, declaration, context)
        return service.peers.map(formattedDecl)
    }

    /// The layer helpers, and for a struct its `ServiceKey` conformance.
    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {
        guard let service = try? ServiceDeclaration(node, declaration, context) else {
            return []
        }
        let conforms = service.isProtocol || protocols.isEmpty ? "" : ": ServiceKey"
        let typeName = type.trimmedDescription
        let code = "extension \(typeName)\(conforms) {\n\(service.members(of: typeName))\n}"
        return formattedDecl(code).as(ExtensionDeclSyntax.self).map { [$0] } ?? []
    }
}

/// A protocol or struct `@Service` is attached to.
private struct ServiceDeclaration {
    let name: String
    let isProtocol: Bool
    let access: String
    let identifier: String

    init(
        _ node: AttributeSyntax,
        _ declaration: some SyntaxProtocol,
        _ context: some MacroExpansionContext
    ) throws {
        if let decl = declaration.as(ProtocolDeclSyntax.self) {
            guard enclosingTypeNames(in: context).isEmpty else {
                throw diagnosticsError(.nestedServiceProtocol, at: decl.name)
            }
            name = plainName(decl.name)
            isProtocol = true
            access = generatedAccess(of: decl)
        } else if let decl = declaration.as(StructDeclSyntax.self) {
            guard decl.genericParameterClause == nil else {
                throw diagnosticsError(.genericService, at: decl.name)
            }
            name = plainName(decl.name)
            isProtocol = false
            access = generatedAccess(of: decl)
        } else {
            throw diagnosticsError(.serviceDeclaration, at: node)
        }
        let explicit = node.arguments?.as(LabeledExprListSyntax.self)?.first?.expression
        let site = MacroSite(of: declaration, in: context)
        identifier = explicit?.trimmedDescription ?? derivedIdentifier(name, at: site, in: context)
    }

    var peers: [String] {
        let provides = """
            \(access)protocol Provides\(name): Sendable {
            var _witness_\(name): ServiceWitness<\(name)Service> { get }
            }
            """
        guard isProtocol else {
            return [provides, "\(access)typealias \(name)Service = \(name)"]
        }
        let key = """
            \(access)enum \(name)Service: ServiceKey {
            \(access)typealias Service = any \(name)
            \(access)typealias Requirement = any Provides\(name)
            \(access)static let id = \(identifier)
            }
            """
        let resolver = """
            \(access)func __resolveYield(_ type: (any \(name)).Type) \
            -> Effect<any \(name), Never, any Provides\(name)> {
            __resolveYield(\(name)Service.self)
            }
            """
        return [provides, key, resolver]
    }

    /// The members of the extension of `type`, the service's name qualified by the types that
    /// enclose it: an extension's lookup does not see their members.
    func members(of type: String) -> String {
        let qualifier = type.hasSuffix(".\(name)") ? String(type.dropLast(name.count)) : ""
        let requirement = "any \(qualifier)Provides\(name)"
        let key = isProtocol ? "\(name)Service" : type
        var members: [String] = []
        if !isProtocol {
            members += [
                "\(access)typealias Service = \(type)",
                "\(access)typealias Requirement = \(requirement)",
                "\(access)static let id = \(identifier)",
            ]
        }
        let instance = isProtocol ? "Self" : type
        members.append(
            """
            \(access)func asLayer() -> Layer<\(requirement), Never, NoRequirements> {
            Layer.succeed(\(key).self, self)
            }
            """
        )
        for effect in ["Effect", "ScopedEffect"] {
            let make = isProtocol ? "make.map { $0 }" : "make"
            members.append(
                """
                \(access)static func layer<Failure: Error, Requirements>(
                _ make: \(effect)<\(instance), Failure, Requirements>
                ) -> Layer<\(requirement), Failure, Requirements> {
                Layer.effect(\(key).self, \(make))
                }
                """
            )
        }
        return members.joined(separator: "\n")
    }
}
