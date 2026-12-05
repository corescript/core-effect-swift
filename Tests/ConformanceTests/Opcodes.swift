import CoreEffect

/// The opcode tables of the interpreter, one per capability, each in a file of its own.
///
/// To implement a capability, add its table in a new file (`Opcodes+Layer.swift`, …), list the
/// table in `tables` and the capability in `claimedCapabilities`.
enum Opcodes {
    typealias Opcode = @Sendable (JSON, Environment) throws -> Effect

    /// The capabilities this adapter implements; every scenario needing only these must pass.
    static let claimedCapabilities: Set<String> = [
        "core", "interruption", "scope", "context", "layer", "test-clock", "schedule",
        "concurrency",
    ]

    private static let tables = [
        core, interruption, scope, context, layer, testClock, schedule, concurrency,
    ]

    /// Every opcode of the claimed capabilities, by name.
    static let all: [String: Opcode] = tables.reduce(into: [:]) { all, table in
        all.merge(table) { existing, _ in existing }
    }
}
