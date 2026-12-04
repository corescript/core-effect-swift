/// A value of any type, carried through the erased runtime.
///
/// CoreScript compiles TypeScript whose types its checker has already settled, so `CoreEffect`
/// moves success values, failures and services as `Any` instead of checking them a second time.
/// A boxed value stays in the isolation domain that created it (the main actor or one `Worker`),
/// which is why `Box` can be `Sendable` without its contents being so: crossing between domains
/// needs an explicit `Sendable` or serialized boundary.
public struct Box: @unchecked Sendable {
    /// The boxed value.
    public let value: Any

    /// Boxes a value.
    public init(_ value: Any) {
        self.value = value
    }

    /// Returns the boxed value as `type`, or throws a defect naming both types when it is not one.
    ///
    /// This is the check at every boundary where erased runtime values meet typed Swift code.
    public func unbox<Value>(as type: Value.Type) throws(TypeMismatchDefect) -> Value {
        guard let typed = value as? Value else {
            throw TypeMismatchDefect(expected: Value.self, actual: Swift.type(of: value))
        }
        return typed
    }
}

/// The defect raised when an erased value is not of the type a typed boundary asserted.
///
/// A mismatch at such a boundary is a bug in the program that asserted the type, so the runtime
/// reports it as a defect rather than a typed failure, and never as undefined behavior.
public struct TypeMismatchDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// The name of the type the boundary asserted.
    public let expected: String
    /// The name of the type the value had.
    public let actual: String

    /// Describes a mismatch between the asserted type and the type of the value.
    public init(expected: Any.Type, actual: Any.Type) {
        self.expected = String(reflecting: expected)
        self.actual = String(reflecting: actual)
    }

    /// A sentence naming both types.
    public var description: String {
        "Expected a value of type \(expected), but the runtime produced \(actual)."
    }
}
