import SwiftSyntax

/// A service as the generated code names it. `Shop.CartStore` is required as
/// `Shop.ProvidesCartStore`, keyed by `Shop.CartStoreService`, and proved by a
/// `_witness_CartStore` property.
struct ServiceName: Hashable {
    /// The path before the name, with its trailing dot, such as `"Shop."`.
    let qualifier: String
    let name: String

    var requirement: String { "\(qualifier)Provides\(name)" }
    var key: String { "\(qualifier)\(name)Service" }
    var witness: String { "_witness_\(name)" }

    /// The service a type name such as `Shop.CartStore` or `any CartStore` names.
    init?(service text: String) {
        var text = unwrapped(text)
        if text.hasPrefix("any ") {
            text = trimmed(String(text.dropFirst(4)))
        }
        guard let (qualifier, name) = splitQualified(text) else {
            return nil
        }
        self.qualifier = qualifier
        self.name = name
    }

    /// The service a requirement protocol such as `Shop.ProvidesCartStore` requires.
    init?(requirement text: String) {
        guard let (qualifier, name) = splitQualified(trimmed(text)), name.hasPrefix("Provides"),
            name.count > "Provides".count
        else {
            return nil
        }
        self.qualifier = qualifier
        self.name = String(name.dropFirst("Provides".count))
    }
}

/// The services a requirement composition such as `(any ProvidesA & ProvidesB)` lists, `[]`
/// for `NoRequirements` or `Any`, or `nil` when it is not such a composition.
func requirementServices(_ composition: String) -> [ServiceName]? {
    var text = unwrapped(composition)
    if text.hasPrefix("any ") {
        text = trimmed(String(text.dropFirst(4)))
    }
    if ["NoRequirements", "Any"].contains(text) {
        return []
    }
    let services = text.split(separator: "&").map { ServiceName(requirement: String($0)) }
    guard services.allSatisfy({ $0 != nil }) else {
        return nil
    }
    return services.compactMap(\.self)
}

/// The first service that appears twice in `services`, by name.
func duplicate(in services: [ServiceName]) -> ServiceName? {
    var seen: Set<String> = []
    return services.first { !seen.insert($0.name).inserted }
}

/// `struct <name>: <requirements> { let _witness_X: ServiceWitness<XService> … }`: a type that
/// conforms to the requirement protocols of `services` and can only be built from witnesses.
func witnessStruct(named name: String, services: [ServiceName]) -> String {
    let requirements = services.map(\.requirement).joined(separator: ", ")
    let fields = services.map { "let \($0.witness): ServiceWitness<\($0.key)>" }
    return "struct \(name): \(requirements) {\n\(fields.joined(separator: "\n"))\n}"
}

/// `<type>(_witness_X: <source(X)>, …)`.
func witnessInitialization(
    of type: String,
    services: [ServiceName],
    from source: (ServiceName) -> String
) -> String {
    let arguments = services.map { "\($0.witness): \(source($0))" }
    return "\(type)(\(arguments.joined(separator: ", ")))"
}

/// `text` without the parentheses around it.
private func unwrapped(_ text: String) -> String {
    var text = trimmed(text)
    while text.hasPrefix("(") && text.hasSuffix(")") {
        text = trimmed(String(text.dropFirst().dropLast()))
    }
    return text
}

private func trimmed(_ text: String) -> String {
    String(text.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
}

/// `("Shop.", "CartStore")` for `Shop.CartStore`, or `nil` when `text` is not a type name.
private func splitQualified(_ text: String) -> (String, String)? {
    let components = text.split(separator: ".", omittingEmptySubsequences: false)
    let isIdentifier = { (component: Substring) in
        !component.isEmpty && component.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
    guard let name = components.last, components.allSatisfy(isIdentifier) else {
        return nil
    }
    let qualifier = components.dropLast().map { "\($0)." }.joined()
    return (qualifier, String(name))
}
