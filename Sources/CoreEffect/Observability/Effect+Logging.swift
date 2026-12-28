extension Effect {
    /// An effect that logs `messages` at `level` through the fiber's logger, then succeeds with
    /// `()`.
    ///
    /// Nothing is logged below ``References/minimumLogLevel``. A ``Cause`` among the messages is
    /// taken out of them and becomes the entry's cause, causes combining when there are several.
    /// The entry carries the fiber's log annotations and spans and the time on its clock.
    public static func log(level: LogLevel, _ messages: [Any]) -> Effect {
        let (values, cause) = separatingCauses(messages)
        return Effect(
            .withLoop { loop in
                let minimum = loop.context[References.minimumLogLevel] as? LogLevel ?? .info
                guard level >= minimum, level != .none else { return .void }
                let logger = loop.context[References.logger] as? any Logger ?? DefaultLogger()
                try logger.log(loop.logEntry(level: level, messages: values, cause: cause))
                return .void
            }
        )
    }

    private static func separatingCauses(_ messages: [Any]) -> ([Box], Cause) {
        var cause = Cause.empty
        var values: [Box] = []
        for message in messages {
            if let logged = message as? Cause {
                cause = Cause.combine(cause, logged)
            } else {
                values.append(Box(message))
            }
        }
        return (values, cause)
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    public static func log(_ messages: Any...) -> Effect {
        log(level: .info, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/trace``.
    public static func logTrace(_ messages: Any...) -> Effect {
        log(level: .trace, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/debug``.
    public static func logDebug(_ messages: Any...) -> Effect {
        log(level: .debug, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/info``.
    public static func logInfo(_ messages: Any...) -> Effect {
        log(level: .info, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/warning``.
    public static func logWarning(_ messages: Any...) -> Effect {
        log(level: .warning, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/error``; a ``Cause`` among them becomes the
    /// entry's cause.
    public static func logError(_ messages: Any...) -> Effect {
        log(level: .error, messages)
    }

    /// An effect that logs `messages` at ``LogLevel/fatal``.
    public static func logFatal(_ messages: Any...) -> Effect {
        log(level: .fatal, messages)
    }

    /// Runs this effect with `value` added to its log annotations under `key`.
    public func annotateLogs(_ key: String, _ value: Any) -> Effect {
        annotateLogs([key: value])
    }

    /// Runs this effect with every entry of `values` added to its log annotations.
    public func annotateLogs(_ values: [String: Any]) -> Effect {
        let added = values.mapValues(Box.init)
        return updateContext { context in
            var annotations = context[References.currentLogAnnotations] as? [String: Any] ?? [:]
            for (key, value) in added { annotations[key] = value.value }
            return context.adding(References.currentLogAnnotations, annotations)
        }
    }

    /// Runs this effect inside a log span labelled `label`, starting now on the fiber's clock;
    /// its log entries report the time since.
    public func withLogSpan(_ label: String) -> Effect {
        let effect = self
        return Effect(
            .withLoop { loop in
                let span = LogSpan(label: label, start: loop.clock.now)
                return effect.updateContext { context in
                    let spans = context[References.currentLogSpans] as? [LogSpan] ?? []
                    return context.adding(References.currentLogSpans, [span] + spans)
                }
            }
        )
    }
}

extension FiberLoop {
    func logEntry(level: LogLevel, messages: [Box], cause: Cause) -> LogEntry {
        LogEntry(
            level: level,
            messages: messages.map(\.value),
            cause: cause,
            annotations: context[References.currentLogAnnotations] as? [String: Any] ?? [:],
            spans: context[References.currentLogSpans] as? [LogSpan] ?? [],
            fiberID: fiber.id,
            timestamp: clock.now
        )
    }
}
