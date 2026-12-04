extension Cause {
    /// What typed recovery (`catch`, `catchIf`, `orElse`) does with a cause.
    enum Recovery {
        /// Recover from this typed failure.
        case recover(Box)
        /// Propagate this cause unchanged by the handler.
        case propagate(Cause)
    }

    /// What typed recovery does with this cause.
    ///
    /// A cause of failures and interruptions recovers through its first failure. A cause holding
    /// a defect bypasses recovery, with its failures elected to defects.
    var recovery: Recovery {
        if hasDefects { return .propagate(electingDefects()) }
        for case .failure(let error) in reasons { return .recover(error) }
        return .propagate(self)
    }

    /// Turns every typed failure into a defect when the cause also holds a defect, as Effect does
    /// when a finalizer's defect joins a failure.
    func electingDefects() -> Cause {
        guard hasDefects, hasFailures else { return self }
        let elected = reasons.map { reason -> Reason in
            guard case .failure(let error) = reason else { return reason }
            return .defect(error)
        }
        return Cause(reasons: elected, annotations: annotations)
    }

    /// Drops typed failures; used when an interruption skips the handlers they were meant for.
    func removingFailures() -> Cause {
        guard hasFailures else { return self }
        return Cause(reasons: reasons.filter { !$0.isFailure }, annotations: annotations)
    }

    /// Appends the interruptions of `other` that this cause does not hold yet.
    func addingInterrupts(from other: Cause) -> Cause {
        var added = reasons
        for case .interruption(let fiberID) in other.reasons {
            let present = added.contains { reason in
                if case .interruption(let existing) = reason { return existing == fiberID }
                return false
            }
            if !present { added.append(.interruption(fiberID: fiberID)) }
        }
        guard added.count != reasons.count else { return self }
        return Cause(reasons: added, annotations: annotations)
    }
}
