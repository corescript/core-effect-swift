import CoreEffect

extension Opcodes {
    /// The `layer` opcodes.
    static let layer: [String: Opcode] = [
        "provideLayer": { node, env in
            try env.interpret(node.field("body")).providing(try layerNode(node.field("layer"), env))
        }
    ]

    /// Maps the layer node `node` onto `CoreEffect.Layer`; a named layer is one value per run.
    private static func layerNode(_ node: JSON, _ env: Environment) throws -> Layer {
        switch try node.field("op").stringValue() {
        case "layerSucceed":
            return .succeed(try node.field("service").stringValue(), try node.field("value"))
        case "layerScoped":
            let service = try node.field("service").stringValue()
            return .effect(service, try env.interpret(node.field("body")))
        case "layerMemoShared":
            return try namedLayer(node, env)
        case "layerFresh":
            return .fresh(try namedLayer(node, env))
        case "layerMerge":
            return .merge(try node.field("layers").arrayValue().map { try layerNode($0, env) })
        case "layerProvide":
            let dependency = try layerNode(node.field("dependency"), env)
            return try layerNode(node.field("layer"), env).providing(dependency)
        case let op:
            throw ConformanceError("unknown layer opcode \(op)")
        }
    }

    private static func namedLayer(_ node: JSON, _ env: Environment) throws -> Layer {
        try env.run.layer(named: node.field("layer").stringValue()) { named in
            try layerNode(named, Environment(run: env.run))
        }
    }
}
