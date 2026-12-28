import CoreEffect

extension Opcodes {
    /// The `concurrency` opcodes; the concurrent form of `all` is in the `core` table.
    static let concurrency: [String: Opcode] = [
        "race": { node, env in
            .race(try env.interpret(node.field("left")), try env.interpret(node.field("right")))
        },
        "queueBounded": { node, _ in
            Queue.bounded(capacity: Int(try node.field("capacity").numberValue()))
        },
        "queueOffer": { node, env in
            try env.handle(node.field("queue").stringValue(), as: Queue.self)
                .offer(try node.field("value"))
        },
        "queueTake": { node, env in
            try env.handle(node.field("queue").stringValue(), as: Queue.self).take
        },
        "semaphoreMake": { node, _ in
            Semaphore.make(permits: Int(try node.field("permits").numberValue()))
        },
        "withPermits": { node, env in
            let semaphore = try env.handle(
                node.field("semaphore").stringValue(),
                as: Semaphore.self
            )
            let permits = Int(try node.field("permits").numberValue())
            return semaphore.withPermits(permits, try env.interpret(node.field("body")))
        },
    ]
}
