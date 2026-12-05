public import CoreEffect

extension Effect where Failure == any Error, Requirements == NoRequirements {
    /// Asserts that the erased effect `erased` succeeds with a `Success` and fails with Swift
    /// errors, as an effect that needs no services.
    ///
    /// The assertion is checked as the effect runs: a value that is not a `Success`, or a typed
    /// failure that is not an `Error`, fails the effect with a `TypeMismatchDefect` defect.
    public init(erased: CoreEffect.Effect, as success: Success.Type) {
        self.init(erased: erased, as: success, failure: (any Error).self, requiring: Any.self)
    }
}

extension Effect {
    /// Asserts that the erased effect `erased` succeeds with a `Success`, fails with a
    /// `Failure`, and needs the services `Requirements`.
    ///
    /// The types are checked as the effect runs: a value that is not a `Success`, or a typed
    /// failure that is not a `Failure`, fails the effect with a `TypeMismatchDefect` defect.
    /// The requirements cannot be checked; the caller vouches for them.
    public init(
        erased: CoreEffect.Effect,
        as success: Success.Type,
        failure: Failure.Type,
        requiring: Requirements.Type
    ) {
        self.init(
            raw:
                erased
                .map { value in try unbox(value, as: Success.self) }
                .catchCause { cause in .failCause(Cause<Failure>(raw: cause).raw) }
        )
    }
}
