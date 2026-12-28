package import CoreEffect

/// A destination for log entries, as Effect's `Logger`.
///
/// The fiber's logger is the value of ``References/Logger``. It is called synchronously on the
/// logging fiber, before the log effect completes; an error it throws makes the log effect die
/// with that error as a defect.
public protocol Logger: Sendable {
    /// Writes `entry`.
    func log(_ entry: LogEntry) throws
}

/// The default logger: writes each entry as one logfmt line, to the unified logging system
/// where the `os` module exists and to standard error elsewhere.
public struct DefaultLogger: Logger {
    /// Creates the default logger.
    public init() {}

    /// Writes `entry` as one logfmt line.
    public func log(_ entry: LogEntry) {
        CoreEffect.DefaultLogger().log(entry.raw)
    }
}

/// A typed logger that runs as an erased logger of its own, such as a test logger wrapping the
/// erased one; the runtime then sees that erased logger itself.
package protocol CoreLoggerConvertible: Logger {
    /// The erased logger this logger is.
    var coreLogger: CoreLogger { get }
}

/// An erased logger, named for the package's modules that do not import `CoreEffect`.
package typealias CoreLogger = any CoreEffect.Logger

extension DefaultLogger: CoreLoggerConvertible {
    package var coreLogger: CoreLogger { CoreEffect.DefaultLogger() }
}

/// Converts loggers between the typed and the erased protocol, so that a logger converted one
/// way and back is the logger it started as.
enum LoggerBridge {
    static func erase(_ logger: any Logger) -> any CoreEffect.Logger {
        (logger as? any CoreLoggerConvertible)?.coreLogger ?? ErasedLogger(logger: logger)
    }

    static func project(_ logger: any CoreEffect.Logger) -> any Logger {
        if let erased = logger as? ErasedLogger { return erased.logger }
        if logger is CoreEffect.DefaultLogger { return DefaultLogger() }
        return CoreLoggerView(coreLogger: logger)
    }
}

/// An erased logger as a typed one.
private struct CoreLoggerView: CoreLoggerConvertible {
    let coreLogger: CoreLogger

    func log(_ entry: LogEntry) throws {
        try coreLogger.log(entry.raw)
    }
}

/// A typed logger as an erased one.
private struct ErasedLogger: CoreEffect.Logger {
    let logger: any Logger

    func log(_ entry: CoreEffect.LogEntry) throws {
        try logger.log(LogEntry(raw: entry))
    }
}
