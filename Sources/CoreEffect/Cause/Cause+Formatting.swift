extension Cause: CustomStringConvertible {
    /// A one-line summary of the reasons in Effect's notation, such as `Cause([Fail("boom")])`.
    public var description: String {
        "Cause([" + reasons.map(\.summary).joined(separator: ", ") + "])"
    }

    /// A multi-line report of every reason, in order, followed by the annotations.
    ///
    /// Each reason is one numbered entry: a failure or defect shows its value (an error's full
    /// description), and an interruption names the interrupting fiber. Spans and source locations
    /// that later stages attach as annotations follow under `Annotations:`.
    public func formattedDescription() -> String {
        guard !reasons.isEmpty else { return "Empty cause" }
        let noun = reasons.count == 1 ? "reason" : "reasons"
        var lines = ["Cause with \(reasons.count) \(noun):"]
        for (index, reason) in reasons.enumerated() {
            let entry = reason.report.split(separator: "\n", omittingEmptySubsequences: false)
            lines.append("  \(index + 1). " + (entry.first.map(String.init) ?? ""))
            lines.append(contentsOf: entry.dropFirst().map { "     " + $0 })
        }
        if !annotations.isEmpty {
            lines.append("Annotations:")
            for key in annotations.keys {
                lines.append("  \(key): " + String(describing: annotations[key] ?? "nil"))
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension Cause.Reason {
    fileprivate var summary: String {
        switch self {
        case .failure(let error): "Fail(\(String(reflecting: error.value)))"
        case .defect(let defect): "Die(\(String(reflecting: defect.value)))"
        case .interruption(let fiberID?): "Interrupt(\(fiberID))"
        case .interruption(nil): "Interrupt(nil)"
        }
    }

    fileprivate var report: String {
        switch self {
        case .failure(let error): "Failure: " + Cause.Reason.describe(error.value)
        case .defect(let defect): "Defect: " + Cause.Reason.describe(defect.value)
        case .interruption(let fiberID?): "Interrupted by fiber #\(fiberID)"
        case .interruption(nil): "Interrupted by Swift task cancellation"
        }
    }

    private static func describe(_ value: Any) -> String {
        let description = String(reflecting: value)
        let type = String(reflecting: Swift.type(of: value))
        return description.hasPrefix(type) ? description : "\(description) (\(type))"
    }
}
