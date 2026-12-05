import CoreEffect

/// Why an effect failed: a flat list of reasons, in the order they occurred.
///
/// Each reason is a typed `Failure`, a ``Defect`` or an interruption, and a cause can hold any
/// mix of them, such as the failure of a body together with the defect of a finalizer that ran
/// after it. A typed cause projects the erased `CoreEffect.Cause`: a failure of another type
/// than `Failure` reads as a defect holding a `TypeMismatchDefect`.
public struct Cause<Failure: Error>: Error, Sendable {
    /// One reason an effect failed.
    public enum Reason: Sendable {
        /// An expected, typed failure.
        case failure(Failure)
        /// An unexpected defect.
        case defect(Defect)
        /// An interruption by the fiber with this ID, or by Swift task cancellation when `nil`.
        case interruption(fiberID: Int?)
    }

    let raw: RawCause

    /// Projects an erased cause, turning failures that are not a `Failure` into defects.
    init(raw: RawCause) {
        guard raw.reasons.contains(where: Cause.isMismatched) else {
            self.raw = raw
            return
        }
        self.raw = RawCause(
            reasons: raw.reasons.map { Reason($0).erased },
            annotations: raw.annotations
        )
    }

    /// Creates a cause from its reasons and annotations.
    public init(reasons: [Reason], annotations: Annotations = Annotations()) {
        raw = RawCause(reasons: reasons.map(\.erased), annotations: annotations.raw)
    }

    /// The reasons, in the order they occurred.
    public var reasons: [Reason] { raw.reasons.map(Reason.init) }

    /// Metadata attached to the cause, such as spans or source locations.
    public var annotations: Annotations { Annotations(raw: raw.annotations) }

    /// The cause with no reasons.
    public static var empty: Cause { Cause(raw: .empty) }

    /// A cause holding one typed failure.
    public static func failure(_ error: Failure) -> Cause {
        Cause(raw: .failure(error))
    }

    /// A cause holding one defect.
    public static func defect(_ defect: any Error) -> Cause {
        Cause(raw: .defect(erasedDefect(defect)))
    }

    /// A cause holding one interruption by the fiber with this ID, or by Swift task cancellation
    /// when `fiberID` is `nil`.
    public static func interruption(fiberID: Int?) -> Cause {
        Cause(raw: .interruption(fiberID: fiberID))
    }

    /// Combines two causes into one flat cause: the reasons of `first`, then those of `second`,
    /// each kept once.
    public static func combine(_ first: Cause, _ second: Cause) -> Cause {
        Cause(raw: .combine(first.raw, second.raw))
    }

    /// Returns the cause with `value` attached under `key`, replacing an earlier value.
    public func annotated(with key: String, _ value: any Sendable) -> Cause {
        Cause(raw: raw.annotated(with: key, value))
    }

    private static func isMismatched(_ reason: RawCause.Reason) -> Bool {
        guard case .failure(let error) = reason else { return false }
        return typedFailure(error.value, as: Failure.self) == nil
    }
}

extension Cause {
    /// Values attached to a cause under string keys.
    public struct Annotations: Sendable {
        let raw: RawCause.Annotations

        init(raw: RawCause.Annotations) {
            self.raw = raw
        }

        /// Creates empty annotations.
        public init() {
            raw = RawCause.Annotations()
        }

        /// Whether no value is attached.
        public var isEmpty: Bool { raw.isEmpty }

        /// The keys of every attached value, sorted.
        public var keys: [String] { raw.keys }

        /// The value attached under `key`, if any.
        public subscript(key: String) -> Any? { raw[key] }
    }
}

extension Cause.Reason {
    init(_ raw: RawCause.Reason) {
        switch raw {
        case .failure(let error):
            do {
                self = .failure(try unboxFailure(error.value, as: Failure.self))
            } catch {
                self = .defect(Defect(box: Box(error)))
            }
        case .defect(let defect):
            self = .defect(Defect(box: defect))
        case .interruption(let fiberID):
            self = .interruption(fiberID: fiberID)
        }
    }

    var erased: RawCause.Reason {
        switch self {
        case .failure(let error): .failure(Box(error))
        case .defect(let defect): .defect(defect.box)
        case .interruption(let fiberID): .interruption(fiberID: fiberID)
        }
    }
}

extension Cause: CustomStringConvertible {
    /// A one-line summary of the reasons in Effect's notation, such as `Cause([Fail(…)])`.
    public var description: String { raw.description }

    /// A multi-line report of every reason, in order, followed by the annotations.
    public func formattedDescription() -> String {
        raw.formattedDescription()
    }
}
