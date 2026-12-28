/// Why an effect failed: a flat list of reasons, in the order they occurred.
///
/// Effect 4 flattened its cause from a tree into a list. Each reason is a typed failure, a defect
/// or an interruption, and a cause can hold any mix of them, for example the failure of a body
/// together with the defect of a finalizer that ran after it. A cause is also an `Error`, so
/// Swift callers can throw one and `Result` can carry one.
public struct Cause: Error, Sendable {
    /// One reason an effect failed.
    public enum Reason: Sendable {
        /// An expected, typed failure carrying the failed value.
        case failure(Box)
        /// An unexpected defect, such as an error thrown where the program did not expect one.
        case defect(Box)
        /// An interruption by the fiber with this ID, or by Swift task cancellation when `nil`.
        case interruption(fiberID: Int?)
    }

    /// The reasons, in the order they occurred.
    public let reasons: [Reason]
    /// Metadata attached to the cause, such as spans or source locations.
    public let annotations: Annotations

    /// Creates a cause from its reasons and annotations.
    public init(reasons: [Reason], annotations: Annotations = Annotations()) {
        self.reasons = reasons
        self.annotations = annotations
    }

    /// The cause with no reasons.
    public static let empty = Cause(reasons: [])

    /// A cause holding one typed failure.
    public static func failure(_ error: Any) -> Cause {
        Cause(reasons: [.failure(Box(error))])
    }

    /// A cause holding one defect.
    public static func defect(_ defect: Any) -> Cause {
        Cause(reasons: [.defect(Box(defect))])
    }

    /// A cause holding one interruption by the fiber with this ID, or by Swift task cancellation
    /// when `fiberID` is `nil`.
    public static func interruption(fiberID: Int?) -> Cause {
        Cause(reasons: [.interruption(fiberID: fiberID)])
    }

    /// Combines two causes into one flat cause: the reasons of `first`, then those of `second`,
    /// each kept once.
    ///
    /// When either cause is empty the other is returned as it is.
    public static func combine(_ first: Cause, _ second: Cause) -> Cause {
        if first.reasons.isEmpty { return second.annotated(merging: first.annotations) }
        if second.reasons.isEmpty { return first.annotated(merging: second.annotations) }
        var reasons: [Reason] = []
        for reason in first.reasons + second.reasons
        where !reasons.contains(where: { $0.isEqual(to: reason) }) {
            reasons.append(reason)
        }
        return Cause(reasons: reasons, annotations: first.annotations.merging(second.annotations))
    }

    /// Returns the cause with `value` attached under `key`, replacing an earlier value.
    public func annotated(with key: String, _ value: Any) -> Cause {
        Cause(reasons: reasons, annotations: annotations.setting(key, value))
    }

    func annotated(merging other: Annotations) -> Cause {
        other.isEmpty ? self : Cause(reasons: reasons, annotations: annotations.merging(other))
    }
}

extension Cause {
    /// Values attached to a cause under string keys.
    public struct Annotations: Sendable {
        private var storage: [String: Box]

        /// Creates empty annotations.
        public init() {
            storage = [:]
        }

        /// Whether no value is attached.
        public var isEmpty: Bool { storage.isEmpty }

        /// The keys of every attached value.
        public var keys: [String] { storage.keys.sorted() }

        /// The value attached under `key`, if any.
        public subscript(key: String) -> Any? { storage[key]?.value }

        func setting(_ key: String, _ value: Any) -> Annotations {
            var copy = self
            copy.storage[key] = Box(value)
            return copy
        }

        /// Keeps the values already here when both hold a key.
        func merging(_ other: Annotations) -> Annotations {
            guard !other.isEmpty else { return self }
            var copy = self
            copy.storage.merge(other.storage) { current, _ in current }
            return copy
        }
    }
}

extension Cause.Reason {
    /// Whether two reasons are the same, for deduplication when causes combine.
    ///
    /// Interruptions compare by fiber ID. Failures and defects compare by `==` when both values
    /// are `Hashable`, by identity when both are class instances, and are otherwise distinct.
    func isEqual(to other: Cause.Reason) -> Bool {
        switch (self, other) {
        case (.interruption(let left), .interruption(let right)):
            return left == right
        case (.failure(let left), .failure(let right)), (.defect(let left), .defect(let right)):
            return Cause.Reason.sameValue(left.value, right.value)
        default:
            return false
        }
    }

    private static func sameValue(_ left: Any, _ right: Any) -> Bool {
        if let left = left as? AnyHashable, let right = right as? AnyHashable {
            return left == right
        }
        guard type(of: left) is AnyClass, type(of: right) is AnyClass else { return false }
        return (left as AnyObject) === (right as AnyObject)
    }
}
