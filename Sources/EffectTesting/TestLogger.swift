package import CoreEffectTesting
public import Effect

/// A logger that keeps every entry in memory, for assertions on what a test logged.
///
/// ``runEffectTest(_:)`` runs every effect with a fresh test logger and every log level enabled.
public final class TestLogger: Logger {
    package let raw: CoreEffectTesting.TestLogger

    package init(raw: CoreEffectTesting.TestLogger) {
        self.raw = raw
    }

    /// A logger with no entries.
    public convenience init() {
        self.init(raw: CoreEffectTesting.TestLogger())
    }

    /// Keeps `entry`.
    public func log(_ entry: LogEntry) {
        raw.log(entry.raw)
    }

    /// The entries logged so far, oldest first.
    public var entries: [LogEntry] {
        raw.entries.map(LogEntry.init(raw:))
    }

    /// Forgets every entry logged so far.
    public func clear() {
        raw.clear()
    }
}

extension TestLogger: CoreLoggerConvertible {
    package var coreLogger: CoreLogger { raw }
}

extension TestLogger {
    /// An effect that succeeds with the test runtime's ``TestLogger``, and dies with a defect
    /// naming the problem outside a test runtime.
    public static var current: Effect<TestLogger, Never, NoRequirements> {
        Effect<CoreEffectTesting.TestLogger, Never, NoRequirements>(
            core: CoreEffectTesting.TestLogger.current
        )
        .map(TestLogger.init(raw:))
    }

    /// An effect that succeeds with the entries the test runtime's logger has captured, oldest
    /// first.
    public static var capturedEntries: Effect<[LogEntry], Never, NoRequirements> {
        current.map(\.entries)
    }
}
