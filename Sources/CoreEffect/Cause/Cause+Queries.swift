extension Cause {
    /// Whether the cause has no reasons.
    public var isEmpty: Bool { reasons.isEmpty }

    /// Whether the cause holds a typed failure.
    public var hasFailures: Bool { reasons.contains { $0.isFailure } }

    /// Whether the cause holds a defect.
    public var hasDefects: Bool { reasons.contains { $0.isDefect } }

    /// Whether the cause holds an interruption.
    public var hasInterrupts: Bool { reasons.contains { $0.isInterruption } }

    /// Whether the cause holds interruptions and nothing else.
    public var hasInterruptsOnly: Bool {
        !reasons.isEmpty && reasons.allSatisfy { $0.isInterruption }
    }

    /// The first typed failure, if any.
    public var firstError: Any? {
        for case .failure(let error) in reasons { return error.value }
        return nil
    }

    /// The first typed failure, or the whole cause when it holds none.
    public func errorResult() -> Result<Any, Cause> {
        for case .failure(let error) in reasons { return .success(error.value) }
        return .failure(self)
    }

    /// The first defect, if any.
    public var firstDefect: Any? {
        for case .defect(let defect) in reasons { return defect.value }
        return nil
    }

    /// The first defect, or the whole cause when it holds none.
    public func defectResult() -> Result<Any, Cause> {
        for case .defect(let defect) in reasons { return .success(defect.value) }
        return .failure(self)
    }

    /// The ID of the first interrupting fiber, if any fiber interrupted.
    public var firstInterruptor: Int? {
        for case .interruption(let fiberID?) in reasons { return fiberID }
        return nil
    }

    /// Every typed failure, in order.
    public var failures: [Any] {
        reasons.compactMap { reason in
            guard case .failure(let error) = reason else { return nil }
            return error.value
        }
    }

    /// Every defect, in order.
    public var defects: [Any] {
        reasons.compactMap { reason in
            guard case .defect(let defect) = reason else { return nil }
            return defect.value
        }
    }

    /// The IDs of every interrupting fiber; interruptions by Swift task cancellation have none.
    public var interruptors: Set<Int> {
        var ids = Set<Int>()
        for case .interruption(let fiberID?) in reasons { ids.insert(fiberID) }
        return ids
    }

    /// Transforms each typed failure in place, keeping defects and interruptions.
    public func mapError(_ transform: (Any) throws -> Any) rethrows -> Cause {
        let mapped = try reasons.map { reason -> Reason in
            guard case .failure(let error) = reason else { return reason }
            return .failure(Box(try transform(error.value)))
        }
        return Cause(reasons: mapped, annotations: annotations)
    }
}

extension Cause.Reason {
    var isFailure: Bool {
        if case .failure = self { return true }
        return false
    }

    var isDefect: Bool {
        if case .defect = self { return true }
        return false
    }

    var isInterruption: Bool {
        if case .interruption = self { return true }
        return false
    }
}
