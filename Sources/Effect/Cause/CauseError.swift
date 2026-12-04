/// The error thrown for a failure that is neither a single kind of typed failure nor an
/// interruption alone: a defect, or a mix of reasons.
///
/// It carries the whole ``Cause``, so nothing about the failure is lost when it crosses into
/// Swift `throws`.
public struct CauseError<Failure: Error>: Error, Sendable, CustomStringConvertible {
    /// The cause of the failure.
    public let cause: Cause<Failure>

    /// Wraps `cause` as an error.
    public init(_ cause: Cause<Failure>) {
        self.cause = cause
    }

    /// The cause's one-line summary.
    public var description: String { cause.description }
}
