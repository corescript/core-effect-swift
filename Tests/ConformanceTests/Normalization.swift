import CoreEffect

/// The normal forms of values and exits that scenarios compare against.
enum Normalization {
    /// A value a program produced as JSON: void is `null`, an `Exit` its normal form.
    static func json(_ value: Any) throws -> JSON {
        switch value {
        case let json as JSON: return json
        case is Void: return .null
        case let bool as Bool: return .bool(bool)
        case let int as Int: return .number(Double(int))
        case let double as Double: return .number(double)
        case let string as String: return .string(string)
        case let exit as Exit: return try self.exit(exit)
        case let items as [Any]: return .array(try items.map(json))
        default: throw ConformanceError("the program produced a value with no JSON form: \(value)")
        }
    }

    /// An exit as `{"kind": "success", "value": …}` or `{"kind": "failure", "reasons": […]}`.
    static func exit(_ exit: Exit) throws -> JSON {
        switch exit {
        case .success(let value):
            .object(["kind": .string("success"), "value": try json(value.value)])
        case .failure(let cause):
            .object(["kind": .string("failure"), "reasons": .array(try reasons(cause))])
        }
    }

    /// A cause's reasons without fiber IDs, each kept once: fails, then dies, then interrupts,
    /// each kind in the order it occurred.
    static func reasons(_ cause: Cause) throws -> [JSON] {
        var normalized: [(rank: Int, reason: JSON)] = []
        for reason in cause.reasons {
            let entry: (Int, JSON) =
                switch reason {
                case .failure(let error):
                    (0, .object(["kind": .string("fail"), "error": try json(error.value)]))
                case .defect(let defect):
                    (1, .object(["kind": .string("die"), "defect": try json(defect.value)]))
                case .interruption:
                    (2, .object(["kind": .string("interrupt")]))
                }
            if !normalized.contains(where: { $0.reason == entry.1 }) { normalized.append(entry) }
        }
        return normalized.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.reason)
    }

    /// The outcome in the shape of `expected`: a success keeps its value only when `expected`
    /// asserts one.
    static func outcome(_ exit: Exit, expected: JSON) throws -> JSON {
        guard case .success = exit, expected["value"] == nil else { return try self.exit(exit) }
        return .object(["kind": .string("success")])
    }
}
