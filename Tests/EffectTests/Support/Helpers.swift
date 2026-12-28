import Effect
import Synchronization

/// A typed error for tests, compared by its message.
struct TestError: Error, Hashable, CustomStringConvertible {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var description: String { "TestError(\(message))" }
}

/// Another typed error, for tests that map between error types.
struct OtherError: Error, Hashable, CustomStringConvertible {
    let code: Int

    var description: String { "OtherError(code: \(code))" }
}

/// An event log that effects append to, for asserting the order things happened in.
final class Log: Sendable {
    private let storage = Mutex<[String]>([])

    /// An effect that appends `entry` when it runs.
    func record(_ entry: String) -> Effect<Void, Never, NoRequirements> {
        .sync { self.append(entry) }
    }

    func append(_ entry: String) {
        storage.withLock { $0.append(entry) }
    }

    var entries: [String] {
        storage.withLock { $0 }
    }
}

extension Exit {
    /// The exit in Effect's notation with fiber IDs dropped: `Success(1)` or
    /// `Failure(Fail(…), Die(…), Interrupt)`.
    var shape: String {
        switch self {
        case .success(let value): "Success(\(String(reflecting: value)))"
        case .failure(let cause): "Failure(\(cause.shape))"
        }
    }
}

extension Cause {
    /// The reasons in Effect's notation with fiber IDs dropped.
    var shape: String {
        reasons.map { reason in
            switch reason {
            case .failure(let error): "Fail(\(String(reflecting: error)))"
            case .defect(let defect): "Die(\(String(reflecting: defect.value)))"
            case .interruption: "Interrupt"
            }
        }
        .joined(separator: ", ")
    }
}

/// Runs `effect` and returns its exit.
func runExit<Success: Sendable, Failure: Error>(
    _ effect: Effect<Success, Failure, NoRequirements>
) async -> Exit<Success, Failure> {
    await Effect.runExit(effect)
}

/// Repeats `effect` forever.
func forever<Failure: Error>(
    _ effect: Effect<Void, Failure, NoRequirements>
) -> Effect<Never, Failure, NoRequirements> {
    effect.flatMap { forever(effect) }
}
