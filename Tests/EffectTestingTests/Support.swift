import Effect
import Synchronization

/// A typed error for tests, compared by its message.
struct TestError: Error, Hashable {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

/// An event log that effects append to, for asserting the order things happened in.
final class Events: Sendable {
    private let storage = Mutex<[String]>([])

    /// An effect that appends `entry` when it runs.
    func record(_ entry: String) -> Effect<Void, Never, NoRequirements> {
        .sync { self.storage.withLock { $0.append(entry) } }
    }

    /// An effect that appends `label@<virtual milliseconds>` when it runs.
    func recordTime(_ label: String) -> Effect<Void, Never, NoRequirements> {
        Effect.currentTimeMilliseconds.flatMap { now in self.record("\(label)@\(now)") }
    }

    var entries: [String] {
        storage.withLock { $0 }
    }
}
