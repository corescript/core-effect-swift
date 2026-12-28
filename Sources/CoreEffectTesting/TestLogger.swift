public import CoreEffect
import Synchronization

/// A logger that keeps every entry in memory, for assertions on what a test logged.
public final class TestLogger: Logger {
    private let captured = Mutex<[LogEntry]>([])

    /// A logger with no entries.
    public init() {}

    /// Keeps `entry`.
    public func log(_ entry: LogEntry) {
        captured.withLock { $0.append(entry) }
    }

    /// The entries logged so far, oldest first.
    public var entries: [LogEntry] {
        captured.withLock { $0 }
    }

    /// Forgets every entry logged so far.
    public func clear() {
        captured.withLock { $0 = [] }
    }
}

extension TestLogger {
    /// An effect that succeeds with the test runtime's ``TestLogger``, and dies with a
    /// ``TestRuntimeDefect`` outside a test runtime.
    public static var current: Effect {
        Effect.reference(References.logger).flatMap { logger in
            guard let logger = logger as? TestLogger else {
                return .die(TestRuntimeDefect.notATestLogger)
            }
            return .succeed(logger)
        }
    }

    /// An effect that succeeds with the entries the test runtime's logger has captured, as a
    /// `[LogEntry]`.
    public static var capturedEntries: Effect {
        current.map { ($0 as! TestLogger).entries }
    }
}
