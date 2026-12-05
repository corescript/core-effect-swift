import CoreEffect

extension Opcodes {
    /// The `core` opcodes.
    static let core: [String: Opcode] = [
        "succeed": { node, _ in .succeed(try node.field("value")) },
        "fail": { node, _ in .fail(try node.field("error")) },
        "die": { node, _ in .die(try node.field("defect")) },
        "syncRecord": { node, env in
            env.run.record(try node.field("label").stringValue()).as(try node.field("value"))
        },
        "recordEvent": { node, env in env.run.record(try node.field("label").stringValue()) },
        "var": { node, env in
            let name = try node.field("name").stringValue()
            return .sync { try env.value(name) }
        },
        "sequence": { node, env in try sequence(try node.field("steps").arrayValue()[...], env) },
        "flatMap": { node, env in
            let then = try node.field("then")
            let name = node["as"]?.string
            return try env.interpret(node.field("body")).flatMap { value in
                try env.binding(name, to: value).interpret(then)
            }
        },
        "loop": { node, env in
            let body = try env.interpret(node.field("body"))
            var chain = Effect.succeed(JSON.null)
            for _ in 0..<Int(try node.field("times").numberValue()) {
                chain = chain.flatMap { _ in body }
            }
            return chain
        },
        "if": conditional,
        "exit": { node, env in
            try env.interpret(node.field("body")).exit.map { try Normalization.exit($0 as! Exit) }
        },
        "catchAll": { node, env in
            let (handler, name) = (try node.field("handler"), node["as"]?.string)
            return try env.interpret(node.field("body")).catch { error in
                try env.binding(name, to: error).interpret(handler)
            }
        },
        "catchTag": { node, env in
            let (handler, name) = (try node.field("handler"), node["as"]?.string)
            let tag = try node.field("tag")
            let matches: @Sendable (Any) -> Bool = { ($0 as? JSON)?["_tag"] == tag }
            return try env.interpret(node.field("body")).catchIf(matches) {
                try env.binding(name, to: $0).interpret(handler)
            }
        },
        "catchCause": { node, env in
            let (handler, name) = (try node.field("handler"), node["as"]?.string)
            return try env.interpret(node.field("body")).catchCause { cause in
                let normalized = JSON.object(["reasons": .array(try Normalization.reasons(cause))])
                return try env.binding(name, to: normalized).interpret(handler)
            }
        },
        "mapError": { node, env in
            let tag = try node.field("tag")
            return try env.interpret(node.field("body")).mapError { error in
                JSON.object(["_tag": tag, "error": try Normalization.json(error)])
            }
        },
        "ensuring": { node, env in
            try env.interpret(node.field("body")).ensuring(env.interpret(node.field("finalizer")))
        },
        "forkChild": { node, env in try env.interpret(node.field("body")).forkChild() },
        "forkDetach": { node, env in try env.interpret(node.field("body")).forkDetached() },
        "join": { node, env in
            try env.handle(node.field("fiber").stringValue(), as: Fiber.self).join
        },
        "refMake": { node, _ in Ref.make(try node.field("value")) },
        "refGet": { node, env in try env.handle(node.field("ref").stringValue(), as: Ref.self).get
        },
        "refUpdate": { node, env in
            let add = try node.field("add").numberValue()
            let ref = try env.handle(node.field("ref").stringValue(), as: Ref.self)
            return ref.update { JSON.number(try ($0 as! JSON).numberValue() + add) }
                .as(JSON.null)
        },
        "deferredMake": { _, _ in Deferred.make() },
        "deferredSucceed": { node, env in
            let deferred = try env.handle(node.field("deferred").stringValue(), as: Deferred.self)
            return deferred.succeed(try node.field("value"))
        },
        "deferredAwait": { node, env in
            try env.handle(node.field("deferred").stringValue(), as: Deferred.self).awaitValue
        },
        "all": { node, env in
            let programs = try node.field("programs").arrayValue().map(env.interpret)
            return .all(programs, concurrency: try concurrency(node["concurrency"]))
        },
    ]

    /// Runs the steps in order; a step's `bind` names its value for every later step.
    private static func sequence(_ steps: ArraySlice<JSON>, _ env: Environment) throws -> Effect {
        guard let step = steps.first else { return .succeed(JSON.null) }
        let effect = try env.interpret(step)
        guard steps.count > 1 else { return effect }
        let name = step["bind"]?.string
        return effect.flatMap { value in
            try sequence(steps.dropFirst(), env.binding(name, to: value))
        }
    }

    private static let conditional: Opcode = { node, env in
        let condition = try node.field("condition")
        let subject: Effect =
            if let ref = condition["ref"]?.string {
                try env.handle(ref, as: Ref.self).get
            } else {
                .sync { try env.value(condition.field("var").stringValue()) }
            }
        let (then, otherwise) = (try node.field("then"), node["else"])
        return subject.flatMap { value in
            let value = try Normalization.json(value)
            let holds =
                if let expected = condition["equals"] {
                    value == expected
                } else {
                    try value.numberValue() < condition.field("lessThan").numberValue()
                }
            if holds { return try env.interpret(then) }
            return try otherwise.map(env.interpret) ?? .succeed(JSON.null)
        }
    }

    private static func concurrency(_ node: JSON?) throws -> Concurrency {
        guard let node else { return .sequential }
        if node.string == "unbounded" { return .unbounded }
        return .bounded(Int(try node.numberValue()))
    }
}
