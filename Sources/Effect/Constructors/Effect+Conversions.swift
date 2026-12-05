import CoreEffect

extension Effect where Requirements == NoRequirements {
    /// An effect that runs `body` and succeeds with its result, or fails with the error it
    /// throws.
    public static func `try`(_ body: @escaping @Sendable () throws(Failure) -> Success) -> Effect {
        Effect(raw: .try { try body() })
    }

    /// An effect that runs the Swift `async` function `body` and succeeds with its result, or
    /// fails with the error it throws.
    ///
    /// `body` runs in a new Swift task that prefers the fiber's executor. Interrupting the fiber
    /// cancels that task and resumes the fiber at once, without waiting for `body` to observe the
    /// cancellation.
    public static func async(
        _ body: @escaping @Sendable () async throws(Failure) -> Success
    ) -> Effect {
        Effect(raw: .async { try await body() })
    }

    /// An effect that suspends the fiber until `register` resumes it with the effect to continue
    /// with.
    ///
    /// Only the first call of `resume` counts; it may come at once or later from any thread.
    /// `register` may return a canceller, which runs if the fiber is interrupted while it waits.
    public static func callback(
        _ register:
            @escaping @Sendable (_ resume: @escaping @Sendable (Effect) -> Void)
            -> Effect<Void, Never, NoRequirements>?
    ) -> Effect {
        Effect(raw: .callback { resume in register { resume($0.raw) }?.raw })
    }

    /// An effect that ends as `exit` did.
    public init(exit: Exit<Success, Failure>) {
        self.init(raw: RawEffect(exit: exit.raw))
    }

    /// An effect that ends as `exit` did.
    public init(_ exit: Exit<Success, Failure>) {
        self.init(exit: exit)
    }

    /// An effect that succeeds with the value of `result` or fails with its error.
    public init(result: Result<Success, Failure>) {
        self.init(raw: Effect.raw(of: result))
    }

    /// An effect that succeeds with the wrapped value of `optional`, or fails with `error` when
    /// it is `nil`; `error` is evaluated each time the effect runs, never when it is built.
    public init(
        optional: Success?,
        orFailWith error: @escaping @Sendable @autoclosure () -> Failure
    ) {
        self.init(raw: optional.map { .succeed($0) } ?? .suspend { .fail(error()) })
    }
}

extension Effect {
    /// An effect that runs `body` and succeeds with its result, or fails with the error it
    /// throws.
    @_disfavoredOverload
    public static func `try`(_ body: @escaping @Sendable () throws(Failure) -> Success) -> Effect {
        Effect(raw: .try { try body() })
    }

    /// An effect that runs the Swift `async` function `body` and succeeds with its result, or
    /// fails with the error it throws.
    @_disfavoredOverload
    public static func async(
        _ body: @escaping @Sendable () async throws(Failure) -> Success
    ) -> Effect {
        Effect(raw: .async { try await body() })
    }

    /// An effect that suspends the fiber until `register` resumes it with the effect to continue
    /// with; `register` may return a canceller.
    @_disfavoredOverload
    public static func callback(
        _ register:
            @escaping @Sendable (_ resume: @escaping @Sendable (Effect) -> Void)
            -> Effect<Void, Never, NoRequirements>?
    ) -> Effect {
        Effect(raw: .callback { resume in register { resume($0.raw) }?.raw })
    }

    /// An effect that ends as `exit` did.
    @_disfavoredOverload
    public init(exit: Exit<Success, Failure>) {
        self.init(raw: RawEffect(exit: exit.raw))
    }

    /// An effect that ends as `exit` did.
    @_disfavoredOverload
    public init(_ exit: Exit<Success, Failure>) {
        self.init(raw: RawEffect(exit: exit.raw))
    }

    /// An effect that succeeds with the value of `result` or fails with its error.
    @_disfavoredOverload
    public init(result: Result<Success, Failure>) {
        self.init(raw: Effect.raw(of: result))
    }

    /// An effect that succeeds with the wrapped value of `optional`, or fails with `error` when
    /// it is `nil`; `error` is evaluated each time the effect runs, never when it is built.
    @_disfavoredOverload
    public init(
        optional: Success?,
        orFailWith error: @escaping @Sendable @autoclosure () -> Failure
    ) {
        self.init(raw: optional.map { .succeed($0) } ?? .suspend { .fail(error()) })
    }

    private static func raw(of result: Result<Success, Failure>) -> RawEffect {
        switch result {
        case .success(let value): .succeed(value)
        case .failure(let error): .fail(error)
        }
    }
}
