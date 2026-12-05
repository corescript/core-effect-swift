import CoreEffect

extension Opcodes {
    /// The `interruption` opcodes.
    static let interruption: [String: Opcode] = [
        "interrupt": { node, env in
            try env.handle(node.field("fiber").stringValue(), as: Fiber.self).interrupt
                .as(JSON.null)
        },
        "interruptSelf": { _, _ in .interrupt },
        "uninterruptible": { node, env in try env.interpret(node.field("body")).uninterruptible },
        "uninterruptibleMask": { node, env in
            let body = try node.field("body")
            return .uninterruptibleMask { restore in
                try env.restoring(with: restore).interpret(body)
            }
        },
        "restore": { node, env in
            guard let restore = env.restore else {
                throw ConformanceError("restore is outside uninterruptibleMask")
            }
            return restore(try env.interpret(node.field("body")))
        },
    ]
}
