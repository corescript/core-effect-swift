import Foundation

#if canImport(os)
    import os
#endif

/// A destination for log entries, as Effect's `Logger`.
///
/// The fiber's logger is the value of ``References/logger``. It is called synchronously on the
/// logging fiber, before the log effect completes; an error it throws makes the log effect die
/// with that error as a defect.
public protocol Logger: Sendable {
    /// Writes `entry`.
    func log(_ entry: LogEntry) throws
}

extension References {
    /// Where log entries go; an `any` ``Logger``, by default ``DefaultLogger``.
    public static let logger = Reference("effect/Logger") { DefaultLogger() as any Logger }

    /// The least severe level that is logged; a ``LogLevel``, by default `.info`.
    public static let minimumLogLevel = Reference("effect/References/MinimumLogLevel") {
        LogLevel.info
    }

    /// The annotations every log entry carries; a `[String: Any]`, by default empty.
    public static let currentLogAnnotations = Reference(
        "effect/References/CurrentLogAnnotations"
    ) { [String: Any]() }

    /// The log spans every log entry reports, innermost first; a `[LogSpan]`, by default empty.
    public static let currentLogSpans = Reference("effect/References/CurrentLogSpans") {
        [LogSpan]()
    }
}

/// The default logger: writes each entry as one logfmt line, to the unified logging system
/// where the `os` module exists and to standard error elsewhere.
public struct DefaultLogger: Logger {
    /// Creates the default logger.
    public init() {}

    /// Writes `entry` as one logfmt line.
    public func log(_ entry: LogEntry) {
        #if canImport(os)
            let logger = os.Logger(subsystem: "dev.corescript.effect", category: "Effect")
            logger.log(
                level: DefaultLogger.type(of: entry.level),
                "\(entry.description, privacy: .public)"
            )
        #else
            FileHandle.standardError.write(Data((entry.description + "\n").utf8))
        #endif
    }

    #if canImport(os)
        private static func type(of level: LogLevel) -> OSLogType {
            switch level {
            case .all, .trace, .debug: .debug
            case .info: .info
            case .warning, .none: .default
            case .error: .error
            case .fatal: .fault
            }
        }
    #endif
}
