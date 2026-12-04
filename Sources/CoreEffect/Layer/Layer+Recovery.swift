/// A policy that reruns an effect after its typed failures, such as a schedule.
///
/// ``Layer/retry(_:)`` takes one; the schedules of the `Schedule` module conform.
public protocol RetryPolicy: Sendable {
    /// An effect that runs `effect`, runs it again after each typed failure while the policy
    /// allows, waiting as the policy says in between, and fails as the last run did once the
    /// policy stops. Defects and interruptions are not retried.
    func retrying(_ effect: Effect) -> Effect
}

extension Layer {
    /// Returns a layer that builds this one, or on a typed failure the layer `handler` returns
    /// for the error, as ``Effect/catch(_:)`` recovers.
    public func `catch`(_ handler: @escaping @Sendable (Any) throws -> Layer) -> Layer {
        Layer(sharing: .direct) { memoMap, scope in
            self.build(with: memoMap, in: scope).catch { error in
                try handler(error).build(with: memoMap, in: scope)
            }
        }
    }

    /// Returns a layer that builds this one, or on any failure the layer `handler` returns for
    /// the cause.
    public func catchCause(_ handler: @escaping @Sendable (Cause) throws -> Layer) -> Layer {
        Layer(sharing: .direct) { memoMap, scope in
            self.build(with: memoMap, in: scope).catchCause { cause in
                try handler(cause).build(with: memoMap, in: scope)
            }
        }
    }

    /// Returns a layer that builds this one, or on a typed failure the layer `fallback` returns.
    public func orElse(_ fallback: @escaping @Sendable () throws -> Layer) -> Layer {
        self.catch { _ in try fallback() }
    }

    /// The layer with its typed failures turned into defects.
    public var orDie: Layer {
        Layer(sharing: .direct) { memoMap, scope in self.build(with: memoMap, in: scope).orDie }
    }

    /// Returns a layer that builds this one, then runs the effect `body` makes of its services
    /// in the layer's scope, and provides the same services; fails if the effect fails.
    public func tap(_ body: @escaping @Sendable (Context) throws -> Effect) -> Layer {
        Layer(sharing: .scoped) { memoMap, scope in
            self.build(with: memoMap, in: scope).flatMap { context in
                try body(try Box(context).unbox(as: Context.self))
                    .as(context)
                    .providingService(Scope.id, scope)
            }
        }
    }

    /// Returns a layer that builds this one and, when it fails with a typed error, runs the
    /// effect `body` makes of the error in the layer's scope before failing with it.
    public func tapError(_ body: @escaping @Sendable (Any) throws -> Effect) -> Layer {
        Layer(sharing: .scoped) { memoMap, scope in
            self.build(with: memoMap, in: scope).catch { error in
                try body(error).andThen(.fail(error)).providingService(Scope.id, scope)
            }
        }
    }

    /// Returns a layer that builds this one and, when it fails, runs the effect `body` makes of
    /// the cause in the layer's scope before failing with it.
    public func tapCause(_ body: @escaping @Sendable (Cause) throws -> Effect) -> Layer {
        Layer(sharing: .scoped) { memoMap, scope in
            self.build(with: memoMap, in: scope).catchCause { cause in
                try body(cause).andThen(.failCause(cause)).providingService(Scope.id, scope)
            }
        }
    }

    /// Returns a layer that builds this one again after a typed failure while `policy` allows.
    ///
    /// Each attempt builds this layer anew rather than sharing the failed build, and a failed
    /// attempt releases what it acquired before the next begins; the layers it depends on are
    /// still shared through the memo map.
    public func retry(_ policy: some RetryPolicy) -> Layer {
        let attempt = unshared
        return .memoized { memoMap, scope in
            policy.retrying(attempt.build(with: memoMap, in: scope))
        }
    }
}
