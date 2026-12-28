import CoreEffect

extension Exit {
    /// Transforms a success value, keeping a failure.
    public func map<NewSuccess>(_ transform: (Success) -> NewSuccess) -> Exit<NewSuccess, Failure> {
        switch self {
        case .success(let value): .success(transform(value))
        case .failure(let cause): .failure(cause)
        }
    }

    /// Transforms the typed failures of a failure, keeping a success.
    public func mapError<NewFailure: Error>(
        _ transform: (Failure) -> NewFailure
    ) -> Exit<Success, NewFailure> {
        switch self {
        case .success(let value): .success(value)
        case .failure(let cause): .failure(cause.mapError(transform))
        }
    }

    /// Returns `onSuccess` of the value or `onFailure` of the cause.
    public func match<Result>(
        onFailure: (Cause<Failure>) throws -> Result,
        onSuccess: (Success) throws -> Result
    ) rethrows -> Result {
        switch self {
        case .success(let value): try onSuccess(value)
        case .failure(let cause): try onFailure(cause)
        }
    }

    /// A void success when every exit succeeded, or one failure combining the causes of all that
    /// failed.
    public static func asVoidAll(_ exits: [Exit]) -> Exit<Void, Failure> {
        Exit<Void, Failure>(raw: .asVoidAll(exits.map(\.raw)))
    }

    /// The exit as a Swift `Result`.
    public var result: Result<Success, Cause<Failure>> {
        switch self {
        case .success(let value): .success(value)
        case .failure(let cause): .failure(cause)
        }
    }

    /// Returns the success value, or throws the failure.
    ///
    /// A cause of typed failures alone throws its first `Failure`; a cause of interruptions alone
    /// throws `CancellationError`; any other cause throws a ``CauseError`` carrying it whole.
    public func value() throws -> Success {
        switch self {
        case .success(let value):
            return value
        case .failure(let cause):
            if cause.hasInterruptsOnly { throw CancellationError() }
            if !cause.hasDefects, !cause.hasInterrupts, let error = cause.firstError {
                throw error
            }
            throw CauseError(cause)
        }
    }
}

extension Result {
    /// The outcome of `exit`: its value, or the cause of its failure.
    public init<ExitFailure: Error>(_ exit: Exit<Success, ExitFailure>)
    where Failure == Cause<ExitFailure> {
        self = exit.result
    }
}
