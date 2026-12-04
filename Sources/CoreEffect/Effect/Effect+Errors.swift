extension Effect {
    /// Runs this effect, then `onFailure` with its cause or `onSuccess` with its value.
    ///
    /// Like every recovery, `onFailure` is skipped while the fiber is interrupted and
    /// interruptible: interruption cannot be caught there.
    public func foldCause(
        onFailure: @escaping @Sendable (Cause) throws -> Effect,
        onSuccess: @escaping @Sendable (Any) throws -> Effect
    ) -> Effect {
        Effect(.fold(onFailure: onFailure, onSuccess: onSuccess), child: self)
    }

    /// Recovers from any failure, defects and interruptions included, with the effect `handler`
    /// builds from the cause.
    public func catchCause(_ handler: @escaping @Sendable (Cause) throws -> Effect) -> Effect {
        Effect(.catchCause(handler), child: self)
    }

    /// Recovers from a typed failure with the effect `handler` builds from the error.
    ///
    /// A cause of failures, or of failures and interruptions, recovers through its first
    /// failure. A cause holding a defect bypasses the handler, with its failures turned into
    /// defects, and a cause of interruptions alone passes through.
    public func `catch`(_ handler: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        catchCause { cause in
            switch cause.recovery {
            case .recover(let error): try handler(error.value)
            case .propagate(let cause): .failCause(cause)
            }
        }
    }

    /// Recovers from a typed failure that `predicate` accepts, as ``catch(_:)`` does; other
    /// failures pass through unchanged.
    public func catchIf(
        _ predicate: @escaping @Sendable (Any) throws -> Bool,
        _ handler: @escaping @Sendable (Any) throws -> Effect
    ) -> Effect {
        catchCause { cause in
            switch cause.recovery {
            case .recover(let error) where try predicate(error.value): try handler(error.value)
            case .recover: .failCause(cause)
            case .propagate(let cause): .failCause(cause)
            }
        }
    }

    /// Recovers from a defect with the effect `handler` builds from it; any other cause passes
    /// through.
    public func catchDefect(_ handler: @escaping @Sendable (Any) throws -> Effect) -> Effect {
        catchCause { cause in
            guard let defect = cause.firstDefect else { return .failCause(cause) }
            return try handler(defect)
        }
    }

    /// Recovers from a typed failure by running `fallback`, as ``catch(_:)`` does.
    public func orElse(_ fallback: @escaping @Sendable () throws -> Effect) -> Effect {
        self.catch { _ in try fallback() }
    }

    /// Transforms the typed failures of this effect's cause, keeping defects and interruptions.
    public func mapError(_ transform: @escaping @Sendable (Any) throws -> Any) -> Effect {
        catchCause { cause in .failCause(try cause.mapError(transform)) }
    }

    /// Runs this effect and succeeds with its outcome as an ``Exit``; never fails.
    ///
    /// While the fiber is interrupted and interruptible the outcome is not captured: the
    /// interruption propagates past it.
    public var exit: Effect {
        Effect(.exit, child: self)
    }

    /// Runs this effect, then the effect `body` builds from its outcome; recovers as ``exit``
    /// does.
    func matchExit(_ body: @escaping @Sendable (Exit) throws -> Effect) -> Effect {
        foldCause(
            onFailure: { cause in try body(.failure(cause)) },
            onSuccess: { value in try body(.succeed(value)) }
        )
    }

    /// Runs this effect, turning any failure into a defect.
    public var orDie: Effect {
        catchCause { cause in
            switch cause.recovery {
            case .recover(let error): .die(error.value)
            case .propagate(let cause): .failCause(cause)
            }
        }
    }
}
