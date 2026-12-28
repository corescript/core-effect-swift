extension Effect {
    /// Runs this effect, failing with a ``TimeoutError`` if it has not finished within `duration`
    /// on the fiber's clock.
    ///
    /// The effect races a sleep: when the sleep wins, the effect is interrupted, and the timeout
    /// fails only once it has finished, its finalizers included.
    public func timeout(after duration: Duration) -> Effect {
        Effect.raceFirst(
            map { Timed.finished(Box($0)) },
            Effect.sleep(for: duration).as(Timed.late)
        )
        .flatMap { outcome in
            switch outcome as? Timed {
            case .finished(let value): .succeed(value.value)
            case .late, nil: .fail(TimeoutError(duration: duration))
            }
        }
    }

    /// Runs this effect and succeeds with its value as an `Optional<Any>`, or with `nil` if it has
    /// not finished within `duration` on the fiber's clock.
    ///
    /// As with ``timeout(after:)``, a late effect is interrupted and waited for.
    public func timeoutOrNil(after duration: Duration) -> Effect {
        Effect.raceFirst(
            map { Optional<Any>.some($0) as Any },
            Effect.sleep(for: duration).as(Optional<Any>.none as Any)
        )
    }
}

/// How a timed effect ended: with its value, or after its deadline.
private enum Timed: Sendable {
    case finished(Box)
    case late
}

/// The failure of an effect that ``Effect/timeout(after:)`` stopped at its deadline.
public struct TimeoutError: Error, Sendable, Equatable, CustomStringConvertible {
    /// How long the effect was allowed to run.
    public let duration: Duration

    /// The failure of an effect that did not finish within `duration`.
    public init(duration: Duration) {
        self.duration = duration
    }

    /// A sentence naming the deadline, as Effect's message.
    public var description: String {
        "Operation timed out after \(duration)"
    }
}
