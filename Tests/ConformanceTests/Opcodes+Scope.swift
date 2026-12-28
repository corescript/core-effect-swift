import CoreEffect

extension Opcodes {
    /// The `scope` opcodes.
    static let scope: [String: Opcode] = [
        "scoped": { node, env in .scoped(try env.interpret(node.field("body"))) },
        "acquireRelease": { node, env in
            let (release, name) = (try node.field("release"), node["as"]?.string)
            return .acquireRelease(acquire: try env.interpret(node.field("acquire"))) { _, exit in
                try env.binding(name, to: Normalization.exit(exit)).interpret(release)
            }
        },
        "addFinalizer": { node, env in
            let (finalizer, name) = (try node.field("finalizer"), node["as"]?.string)
            return Effect.addFinalizer { exit in
                try env.binding(name, to: Normalization.exit(exit)).interpret(finalizer)
            }
            .as(JSON.null)
        },
    ]
}
