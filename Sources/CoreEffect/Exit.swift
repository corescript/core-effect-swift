/// How an effect ended: with a value, or with the cause of its failure.
public enum Exit: Sendable {
    /// The effect succeeded with this value.
    case success(Box)
    /// The effect failed for this cause.
    case failure(Cause)

    /// A success with `value`.
    public static func succeed(_ value: Any) -> Exit {
        .success(Box(value))
    }

    /// A success with no meaningful value (`()`).
    public static let void = Exit.success(Box(()))

    /// A failure with the typed error `error`.
    public static func fail(_ error: Any) -> Exit {
        .failure(.failure(error))
    }

    /// A failure for `cause`.
    public static func failCause(_ cause: Cause) -> Exit {
        .failure(cause)
    }

    /// A failure with the defect `defect`.
    public static func die(_ defect: Any) -> Exit {
        .failure(.defect(defect))
    }

    /// An interruption by the fiber with this ID, or by Swift task cancellation when `nil`.
    public static func interrupt(fiberID: Int?) -> Exit {
        .failure(.interruption(fiberID: fiberID))
    }

    /// Whether the effect succeeded.
    public var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    /// Whether the effect failed.
    public var isFailure: Bool { !isSuccess }

    /// Whether the effect failed with a defect.
    public var hasDefects: Bool { cause?.hasDefects ?? false }

    /// Whether the effect failed with an interruption.
    public var hasInterrupts: Bool { cause?.hasInterrupts ?? false }

    /// The cause of the failure, or `nil` for a success.
    public var cause: Cause? {
        guard case .failure(let cause) = self else { return nil }
        return cause
    }

    /// Transforms a success value, keeping a failure.
    public func map(_ transform: (Any) throws -> Any) rethrows -> Exit {
        guard case .success(let value) = self else { return self }
        return .success(Box(try transform(value.value)))
    }

    /// Transforms the typed failures of a failure, keeping a success.
    public func mapError(_ transform: (Any) throws -> Any) rethrows -> Exit {
        guard case .failure(let cause) = self else { return self }
        return .failure(try cause.mapError(transform))
    }

    /// Returns `onSuccess` of the value or `onFailure` of the cause.
    public func match<Result>(
        onFailure: (Cause) throws -> Result,
        onSuccess: (Any) throws -> Result
    ) rethrows -> Result {
        switch self {
        case .success(let value): try onSuccess(value.value)
        case .failure(let cause): try onFailure(cause)
        }
    }

    /// A void success when every exit succeeded, or one failure combining the causes of all that
    /// failed.
    public static func asVoidAll(_ exits: [Exit]) -> Exit {
        let reasons = exits.flatMap { $0.cause?.reasons ?? [] }
        return reasons.isEmpty ? .void : .failure(Cause(reasons: reasons))
    }

    /// The exit as a Swift `Result`.
    public var result: Result<Any, Cause> {
        switch self {
        case .success(let value): .success(value.value)
        case .failure(let cause): .failure(cause)
        }
    }

    /// Returns the success value or throws the failure.
    ///
    /// A cause of typed failures alone throws its first failure when that is a Swift `Error`; a
    /// cause of interruptions alone throws `CancellationError`; any other cause throws the
    /// `Cause` itself, so nothing is lost.
    public func value() throws -> Any {
        switch self {
        case .success(let value):
            return value.value
        case .failure(let cause):
            if cause.hasInterruptsOnly { throw CancellationError() }
            if !cause.hasDefects, !cause.hasInterrupts, let error = cause.firstError as? any Error {
                throw error
            }
            throw cause
        }
    }
}

extension Exit: CustomStringConvertible {
    /// A one-line summary in Effect's notation, such as `Success(1)` or
    /// `Failure(Cause([Fail("boom")]))`.
    public var description: String {
        switch self {
        case .success(let value): "Success(\(String(reflecting: value.value)))"
        case .failure(let cause): "Failure(\(cause))"
        }
    }
}
