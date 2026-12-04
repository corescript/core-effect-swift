import CoreEffect

/// The severity of a log entry, ordered from ``all`` to ``none``, as Effect's `LogLevel`.
///
/// ``all`` and ``none`` are thresholds for ``References/MinimumLogLevel``: `.all` lets every
/// entry through and `.none` none.
public enum LogLevel: Int, Sendable, Comparable, CaseIterable, CustomStringConvertible {
    /// The lowest threshold, below every severity.
    case all
    /// Fine-grained tracing.
    case trace
    /// Diagnostics for debugging.
    case debug
    /// Routine information; the level of ``Effect/log(_:)``.
    case info
    /// Something unexpected that the program handles.
    case warning
    /// A failure.
    case error
    /// A failure the program cannot recover from.
    case fatal
    /// The highest threshold, above every severity.
    case none

    /// Whether `lhs` is less severe than `rhs`.
    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The level's label in log lines, as Effect writes it: `INFO`, `WARN`, ….
    public var description: String { raw.description }

    var raw: CoreEffect.LogLevel {
        switch self {
        case .all: .all
        case .trace: .trace
        case .debug: .debug
        case .info: .info
        case .warning: .warning
        case .error: .error
        case .fatal: .fatal
        case .none: .none
        }
    }

    init(raw: CoreEffect.LogLevel) {
        switch raw {
        case .all: self = .all
        case .trace: self = .trace
        case .debug: self = .debug
        case .info: self = .info
        case .warning: self = .warning
        case .error: self = .error
        case .fatal: self = .fatal
        case .none: self = .none
        }
    }
}
