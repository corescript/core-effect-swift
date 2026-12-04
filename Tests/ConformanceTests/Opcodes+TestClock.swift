import CoreEffect
import CoreEffectTesting

extension Opcodes {
    /// The `test-clock` opcodes.
    static let testClock: [String: Opcode] = [
        "sleep": { node, _ in
            .sleep(for: .milliseconds(try node.field("millis").numberValue())).as(JSON.null)
        },
        "testClockAdjust": { node, _ in
            TestClock.advance(by: .milliseconds(try node.field("millis").numberValue()))
                .as(JSON.null)
        },
        "recordTime": { node, env in
            let label = try node.field("label").stringValue()
            return Effect.currentTimeMilliseconds.flatMap { now in
                env.run.record("\(label)@\(now)")
            }
        },
        "timeout": { node, env in
            let duration = Duration.milliseconds(try node.field("millis").numberValue())
            return try env.interpret(node.field("body")).timeout(after: duration)
                .mapError { error in
                    error is TimeoutError ? JSON.object(["_tag": .string("TimeoutError")]) : error
                }
        },
    ]
}
