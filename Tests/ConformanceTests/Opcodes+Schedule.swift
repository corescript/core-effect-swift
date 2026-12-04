import CoreEffect

extension Opcodes {
    /// The `schedule` opcodes.
    static let schedule: [String: Opcode] = [
        "retry": { node, env in
            try env.interpret(node.field("body")).retry(try policy(node))
        },
        "repeat": { node, env in
            try env.interpret(node.field("body")).repeat(try policy(node))
        },
    ]

    /// The node's schedule, limited to `times` recurrences of its input when the node has
    /// `times`, as Effect's `retry` and `repeat` options build it.
    private static func policy(_ node: JSON) throws -> Schedule {
        let schedule = try scheduleNode(node.field("schedule"))
        guard let times = node["times"] else { return schedule }
        return schedule.passthrough().upTo(times: Int(try times.numberValue()))
    }

    /// Maps a schedule node onto ``Schedule``.
    private static func scheduleNode(_ node: JSON) throws -> Schedule {
        switch try node.field("op").stringValue() {
        case "scheduleRecurs":
            return .recurs(Int(try node.field("times").numberValue()))
        case "scheduleSpaced":
            return .spaced(by: .milliseconds(try node.field("millis").numberValue()))
        case "scheduleExponential":
            let base = Duration.milliseconds(try node.field("millis").numberValue())
            return .exponential(base: base, factor: try node["factor"]?.numberValue() ?? 2)
        case let op:
            throw ConformanceError("unknown schedule node \(op)")
        }
    }
}
