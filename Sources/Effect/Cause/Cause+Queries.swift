import CoreEffect

extension Cause {
    /// Whether the cause has no reasons.
    public var isEmpty: Bool { raw.isEmpty }

    /// Whether the cause holds a typed failure.
    public var hasFailures: Bool { raw.hasFailures }

    /// Whether the cause holds a defect.
    public var hasDefects: Bool { raw.hasDefects }

    /// Whether the cause holds an interruption.
    public var hasInterrupts: Bool { raw.hasInterrupts }

    /// Whether the cause holds interruptions and nothing else.
    public var hasInterruptsOnly: Bool { raw.hasInterruptsOnly }

    /// The first typed failure, if any.
    public var firstError: Failure? {
        raw.firstError.flatMap { typedFailure($0, as: Failure.self) }
    }

    /// The first typed failure, or the whole cause when it holds none.
    public func errorResult() -> Result<Failure, Cause> {
        guard let error = firstError else { return .failure(self) }
        return .success(error)
    }

    /// The first defect, if any.
    public var firstDefect: Defect? {
        raw.firstDefect.map { Defect(box: Box($0)) }
    }

    /// The first defect, or the whole cause when it holds none.
    public func defectResult() -> Result<Defect, Cause> {
        guard let defect = firstDefect else { return .failure(self) }
        return .success(defect)
    }

    /// The ID of the first interrupting fiber, if any fiber interrupted.
    public var firstInterruptor: Int? { raw.firstInterruptor }

    /// Every typed failure, in order.
    public var failures: [Failure] {
        raw.failures.compactMap { typedFailure($0, as: Failure.self) }
    }

    /// Every defect, in order.
    public var defects: [Defect] {
        raw.defects.map { Defect(box: Box($0)) }
    }

    /// The IDs of every interrupting fiber; interruptions by Swift task cancellation have none.
    public var interruptors: Set<Int> { raw.interruptors }

    /// Transforms each typed failure in place, keeping defects and interruptions.
    public func mapError<NewFailure: Error>(
        _ transform: (Failure) -> NewFailure
    ) -> Cause<NewFailure> {
        Cause<NewFailure>(
            reasons: reasons.map { reason -> Cause<NewFailure>.Reason in
                switch reason {
                case .failure(let error): .failure(transform(error))
                case .defect(let defect): .defect(defect)
                case .interruption(let fiberID): .interruption(fiberID: fiberID)
                }
            },
            annotations: Cause<NewFailure>.Annotations(raw: raw.annotations)
        )
    }
}
