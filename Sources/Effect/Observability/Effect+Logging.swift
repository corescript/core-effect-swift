import CoreEffect

// The log effects come twice, as the constructors do: an overload that needs no annotation and a
// disfavored one for any failure and requirements, which a contextual type selects.

extension Effect where Success == Void, Failure == Never, Requirements == NoRequirements {
    /// An effect that logs `messages` at `level` through the fiber's logger, then succeeds.
    ///
    /// Nothing is logged below ``References/MinimumLogLevel``, and `.none` never logs. A
    /// ``Cause`` among the messages is taken out of them and becomes the entry's cause, causes
    /// combining when there are several. The entry carries the fiber's log annotations and spans
    /// and the time on its clock.
    public static func log(level: LogLevel, _ messages: [any Sendable]) -> Effect {
        Effect(raw: logEffect(level, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    public static func log(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.info, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/trace``.
    public static func logTrace(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.trace, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/debug``.
    public static func logDebug(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.debug, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    public static func logInfo(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.info, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/warning``.
    public static func logWarning(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.warning, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/error``; a ``Cause`` among them becomes the
    /// entry's cause.
    public static func logError(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.error, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/fatal``.
    public static func logFatal(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.fatal, messages))
    }
}

extension Effect where Success == Void {
    /// An effect that logs `messages` at `level` through the fiber's logger, then succeeds.
    @_disfavoredOverload
    public static func log(level: LogLevel, _ messages: [any Sendable]) -> Effect {
        Effect(raw: logEffect(level, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    @_disfavoredOverload
    public static func log(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.info, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/trace``.
    @_disfavoredOverload
    public static func logTrace(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.trace, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/debug``.
    @_disfavoredOverload
    public static func logDebug(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.debug, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    @_disfavoredOverload
    public static func logInfo(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.info, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/warning``.
    @_disfavoredOverload
    public static func logWarning(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.warning, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/error``.
    @_disfavoredOverload
    public static func logError(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.error, messages))
    }

    /// An effect that logs `messages` at ``LogLevel/fatal``.
    @_disfavoredOverload
    public static func logFatal(_ messages: any Sendable...) -> Effect {
        Effect(raw: logEffect(.fatal, messages))
    }
}

extension Effectful {
    func rawAnnotateLogs(_ values: [String: any Sendable]) -> RawEffect {
        eraseToCoreEffect().annotateLogs(values)
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect with `value` added to its log annotations under `key`.
    public func annotateLogs(
        _ key: String,
        _ value: any Sendable
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawAnnotateLogs([key: value]))
    }

    /// Runs the effect with every entry of `values` added to its log annotations.
    public func annotateLogs(
        _ values: [String: any Sendable]
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawAnnotateLogs(values))
    }

    /// Runs the effect inside a log span labelled `label`, starting now on the fiber's clock; its
    /// log entries report the time since.
    public func withLogSpan(_ label: String) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().withLogSpan(label))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect with `value` added to its log annotations under `key`.
    public func annotateLogs(
        _ key: String,
        _ value: any Sendable
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawAnnotateLogs([key: value]))
    }

    /// Runs the scoped effect with every entry of `values` added to its log annotations.
    public func annotateLogs(
        _ values: [String: any Sendable]
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawAnnotateLogs(values))
    }

    /// Runs the scoped effect inside a log span labelled `label`, starting now on the fiber's
    /// clock.
    public func withLogSpan(_ label: String) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().withLogSpan(label))
    }
}

/// A typed cause, which the erased logger recognizes only as its erased cause.
private protocol LoggedCause {
    var erasedCause: RawCause { get }
}

extension Cause: LoggedCause {
    fileprivate var erasedCause: RawCause { raw }
}

private func logEffect(_ level: LogLevel, _ messages: [any Sendable]) -> RawEffect {
    .log(level: level.raw, messages.map { ($0 as? any LoggedCause)?.erasedCause ?? $0 })
}
