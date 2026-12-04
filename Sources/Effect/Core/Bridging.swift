import CoreEffect

// The typed module's names for the erased types it wraps. Typed wrappers hold one of these as
// `raw` and add only types; erased values come back into typed code through `unbox(_:as:)` and
// `typedFailure(_:as:)`, so a mismatch is a `TypeMismatchDefect`, never a crash.

typealias RawEffect = CoreEffect.Effect
typealias RawCause = CoreEffect.Cause
typealias RawExit = CoreEffect.Exit
typealias RawFiber = CoreEffect.Fiber
typealias RawScope = CoreEffect.Scope
typealias RawContext = CoreEffect.Context
typealias RawLayer = CoreEffect.Layer

/// Returns the erased `value` as a `Value`, or throws the defect naming both types.
///
/// Inside an erased closure the thrown defect fails the fiber with that defect.
func unbox<Value>(_ value: Any, as type: Value.Type = Value.self) throws(TypeMismatchDefect)
    -> Value
{
    try Box(value).unbox(as: type)
}

/// The typed failure that the erased failure `value` stands for, or `nil` when it is none.
///
/// A failure type that conforms to ``ErasedFailureBridging`` also accepts the erased values it
/// bridges, such as ``Done`` accepting `CoreEffect.Cause.Done`.
func typedFailure<Failure: Error>(_ value: Any, as type: Failure.Type = Failure.self) -> Failure? {
    if let failure = try? unbox(value, as: Failure.self) { return failure }
    guard let bridging = Failure.self as? any ErasedFailureBridging.Type else { return nil }
    return bridging.init(erasedFailure: value) as? Failure
}

/// Returns the typed failure that the erased failure `value` stands for, or throws the defect
/// naming both types.
func unboxFailure<Failure: Error>(_ value: Any, as type: Failure.Type = Failure.self)
    throws(TypeMismatchDefect) -> Failure
{
    guard let failure = typedFailure(value, as: Failure.self) else {
        throw TypeMismatchDefect(expected: Failure.self, actual: Swift.type(of: value))
    }
    return failure
}

/// A typed failure that also stands for erased failure values of another type.
protocol ErasedFailureBridging: Error {
    /// The typed failure for `erasedFailure`, or `nil` when it stands for none.
    init?(erasedFailure: Any)
}

/// The erased defect value of a typed defect: the value a ``Defect`` wraps, or the error itself.
func erasedDefect(_ defect: any Error) -> Any {
    (defect as? Defect)?.value ?? defect
}
