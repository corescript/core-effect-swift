import CoreEffect

extension Opcodes {
    /// The `context` opcodes.
    ///
    /// Services and references share one namespace of IDs, so providing a reference is providing
    /// a service under its name.
    static let context: [String: Opcode] = [
        "provideService": { node, env in
            let service = try node.field("service").stringValue()
            return try env.interpret(node.field("body"))
                .providingService(service, try node.field("value"))
        },
        "serviceGet": { node, _ in .service(try node.field("service").stringValue()) },
        "referenceGet": { node, env in
            let name = try node.field("reference").stringValue()
            guard let reference = env.run.reference(name) else { return .service(name) }
            return .reference(reference)
        },
    ]
}
