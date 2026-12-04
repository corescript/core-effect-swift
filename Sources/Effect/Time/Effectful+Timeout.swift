import CoreEffect

// CS-0001's `timeout(after:)` "fails with `TimeoutError`", but Swift has one failure type per
// effect and no unions. An effect that cannot fail times out with exactly `TimeoutError`, and so
// does one that already fails with it; any other failure type widens to `any Error`, from which
// `error as? TimeoutError` recovers the timeout. That keeps the common case precise and every
// case sound without a sum type to unwrap; `timeoutOrNil(after:)` keeps the failure type when it
// matters.

extension Effectful {
    func rawTimeout(after duration: Duration) -> RawEffect {
        eraseToCoreEffect().timeout(after: duration)
            .mapError { error in
                (error as? CoreEffect.TimeoutError).map { TimeoutError(duration: $0.duration) }
                    ?? error
            }
    }

    func rawTimeoutOrNil(after duration: Duration) -> RawEffect {
        eraseToCoreEffect().timeoutOrNil(after: duration)
            .map { value in
                try unbox(value, as: Any?.self).map { try unbox($0, as: Success.self) } as Any
            }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect, failing with a ``TimeoutError`` if it has not finished within `duration`
    /// on the fiber's clock; its own failures widen to `any Error` alongside.
    ///
    /// When the deadline passes, the effect is interrupted, and the timeout fails only once it
    /// has finished, its finalizers included.
    @_disfavoredOverload
    public func timeout(after duration: Duration) -> Effect<Success, any Error, Requirements> {
        Effect(raw: rawTimeout(after: duration))
    }

    /// Runs the effect and succeeds with its value, or with `nil` if it has not finished within
    /// `duration` on the fiber's clock.
    ///
    /// As with ``timeout(after:)``, a late effect is interrupted and waited for.
    public func timeoutOrNil(after duration: Duration) -> Effect<Success?, Failure, Requirements> {
        Effect(raw: rawTimeoutOrNil(after: duration))
    }
}

extension Effectful where ScopeKind == Unscoped, Failure == Never {
    /// Runs the effect, failing with a ``TimeoutError`` if it has not finished within `duration`
    /// on the fiber's clock.
    ///
    /// When the deadline passes, the effect is interrupted, and the timeout fails only once it
    /// has finished, its finalizers included.
    public func timeout(after duration: Duration) -> Effect<Success, TimeoutError, Requirements> {
        Effect(raw: rawTimeout(after: duration))
    }
}

extension Effectful where ScopeKind == Unscoped, Failure == TimeoutError {
    /// Runs the effect, failing with a ``TimeoutError`` if it has not finished within `duration`
    /// on the fiber's clock.
    public func timeout(after duration: Duration) -> Effect<Success, TimeoutError, Requirements> {
        Effect(raw: rawTimeout(after: duration))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect, failing with a ``TimeoutError`` if it has not finished within
    /// `duration`; its own failures widen to `any Error` alongside.
    @_disfavoredOverload
    public func timeout(after duration: Duration)
        -> ScopedEffect<Success, any Error, Requirements>
    {
        ScopedEffect(raw: rawTimeout(after: duration))
    }

    /// Runs the scoped effect and succeeds with its value, or with `nil` if it has not finished
    /// within `duration`.
    public func timeoutOrNil(
        after duration: Duration
    ) -> ScopedEffect<Success?, Failure, Requirements> {
        ScopedEffect(raw: rawTimeoutOrNil(after: duration))
    }
}

extension Effectful where ScopeKind == Scoped, Failure == Never {
    /// Runs the scoped effect, failing with a ``TimeoutError`` if it has not finished within
    /// `duration`.
    public func timeout(after duration: Duration)
        -> ScopedEffect<Success, TimeoutError, Requirements>
    {
        ScopedEffect(raw: rawTimeout(after: duration))
    }
}

extension Effectful where ScopeKind == Scoped, Failure == TimeoutError {
    /// Runs the scoped effect, failing with a ``TimeoutError`` if it has not finished within
    /// `duration`.
    public func timeout(after duration: Duration)
        -> ScopedEffect<Success, TimeoutError, Requirements>
    {
        ScopedEffect(raw: rawTimeout(after: duration))
    }
}

/// The failure of an effect that ``Effectful/timeout(after:)`` stopped at its deadline.
public struct TimeoutError: Error, Sendable, Equatable, CustomStringConvertible {
    /// How long the effect was allowed to run.
    public let duration: Duration

    /// The failure of an effect that did not finish within `duration`.
    public init(duration: Duration) {
        self.duration = duration
    }

    /// A sentence naming the deadline, as Effect's message.
    public var description: String {
        CoreEffect.TimeoutError(duration: duration).description
    }
}

extension TimeoutError: ErasedFailureBridging {
    init?(erasedFailure: Any) {
        guard let timeout = erasedFailure as? CoreEffect.TimeoutError else { return nil }
        self.init(duration: timeout.duration)
    }
}
