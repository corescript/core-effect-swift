import CoreEffect

/// How an effect ended: with a value, or with the ``Cause`` of its failure.
public enum Exit<Success, Failure: Error> {
    /// The effect succeeded with this value.
    case success(Success)
    /// The effect failed for this cause.
    case failure(Cause<Failure>)

    /// Projects an erased exit; a success value that is not a `Success` reads as a defect
    /// holding a `TypeMismatchDefect`.
    init(raw: RawExit) {
        switch raw {
        case .success(let value):
            do {
                self = .success(try value.unbox(as: Success.self))
            } catch {
                self = .failure(Cause(raw: .defect(error)))
            }
        case .failure(let cause):
            self = .failure(Cause(raw: cause))
        }
    }

    /// The erased exit.
    var raw: RawExit {
        switch self {
        case .success(let value): .success(Box(value))
        case .failure(let cause): .failure(cause.raw)
        }
    }

    /// A success with `value`.
    public static func succeed(_ value: Success) -> Exit {
        .success(value)
    }

    /// A failure with the typed error `error`.
    public static func fail(_ error: Failure) -> Exit {
        .failure(.failure(error))
    }

    /// A failure for `cause`.
    public static func failCause(_ cause: Cause<Failure>) -> Exit {
        .failure(cause)
    }

    /// A failure with the defect `defect`.
    public static func die(_ defect: any Error) -> Exit {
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
    public var cause: Cause<Failure>? {
        guard case .failure(let cause) = self else { return nil }
        return cause
    }
}

extension Exit: Sendable where Success: Sendable {}

extension Exit where Success == Void {
    /// A success with no meaningful value.
    public static var void: Exit { .success(()) }
}

extension Exit: CustomStringConvertible {
    /// A one-line summary in Effect's notation, such as `Success(1)` or
    /// `Failure(Cause([Fail(…)]))`.
    public var description: String { raw.description }
}
