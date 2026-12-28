import CoreEffect

/// Selects the mode of `Effect.all` that succeeds with every outcome as a `Result`.
public enum AllResultMode: Sendable {
    /// One `Result` per effect, in input order; only defects and interruptions fail the whole.
    case result
}

/// Selects the mode of `Effect.all` that succeeds with every value or fails with every typed
/// failure.
public enum AllValidateMode: Sendable {
    /// The values when every effect succeeds; otherwise every effect still runs and the whole
    /// fails with a ``ValidationFailure``.
    case validate
}

/// The failure of `Effect.all` in ``AllValidateMode/validate`` mode: one entry per effect, its
/// typed failure or `nil` when it succeeded.
public struct ValidationFailure<Failure: Error>: Error, Sendable {
    /// Each effect's typed failure, or `nil` when it succeeded, in input order.
    public let failures: [Failure?]

    /// A validation failure with `failures`.
    public init(_ failures: [Failure?]) {
        self.failures = failures
    }
}

extension Effect {
    /// Runs `effects` and succeeds with their values, in input order.
    ///
    /// Run concurrently, the first failure interrupts the effects still running, and the whole
    /// fails with the causes of every effect that failed other than by that interruption.
    public static func all<Effects: Sequence>(
        _ effects: Effects,
        concurrency: Concurrency = .sequential
    ) -> Effect
    where
        Effects.Element: Effectful, Effects.Element.ScopeKind == Unscoped,
        Effects.Element.Success: Sendable, Success == [Effects.Element.Success],
        Failure == Effects.Element.Failure, Requirements == Effects.Element.Requirements
    {
        Effect(
            raw: rawAll(effects, concurrency, .default)
                .map(typedArray(Effects.Element.Success.self))
        )
    }

    /// Runs `effects` and succeeds with each outcome as a `Result`, in input order; defects and
    /// interruptions still fail the whole.
    public static func all<Effects: Sequence>(
        _ effects: Effects,
        concurrency: Concurrency = .sequential,
        mode: AllResultMode
    ) -> Effect
    where
        Effects.Element: Effectful, Effects.Element.ScopeKind == Unscoped,
        Effects.Element.Success: Sendable,
        Success == [Result<Effects.Element.Success, Effects.Element.Failure>],
        Failure == Never, Requirements == Effects.Element.Requirements
    {
        typealias Element = Effects.Element
        return Effect(
            raw: rawAll(effects, concurrency, .result).map { exits in
                try unbox(exits, as: [Any].self).map { exit in
                    try Exit<Element.Success, Element.Failure>(raw: unbox(exit, as: RawExit.self))
                        .typedResult()
                }
            }
        )
    }

    /// Runs `effects` and succeeds with their values when every one succeeds; otherwise every
    /// effect still runs and the whole fails with each typed failure.
    public static func all<Effects: Sequence>(
        _ effects: Effects,
        concurrency: Concurrency = .sequential,
        mode: AllValidateMode
    ) -> Effect
    where
        Effects.Element: Effectful, Effects.Element.ScopeKind == Unscoped,
        Effects.Element.Success: Sendable, Success == [Effects.Element.Success],
        Failure == ValidationFailure<Effects.Element.Failure>,
        Requirements == Effects.Element.Requirements
    {
        typealias Element = Effects.Element
        return Effect(
            raw: rawAll(effects, concurrency, .validate)
                .map(typedArray(Element.Success.self))
                .mapError { failures in
                    ValidationFailure(
                        try unbox(failures, as: [Any?].self).map { failure in
                            try failure.map { try unboxFailure($0, as: Element.Failure.self) }
                        }
                    )
                }
        )
    }

    /// Runs the effects of a parameter pack and succeeds with their values as a tuple.
    public static func all<each Value>(
        _ effects: repeat Effect<each Value, Failure, Requirements>,
        concurrency: Concurrency = .sequential
    ) -> Effect where Success == (repeat each Value) {
        var raws: [RawEffect] = []
        for effect in repeat each effects { raws.append(effect.raw) }
        return Effect(
            raw: RawEffect.all(raws, concurrency: concurrency.raw).map { values in
                let values = try unbox(values, as: [Any].self)
                var index = 0
                func next<Element>(_: Element.Type) throws -> Element {
                    defer { index += 1 }
                    return try unbox(values[index], as: Element.self)
                }
                return (repeat try next((each Value).self))
            }
        )
    }
}

extension ScopedEffect {
    /// Runs `effects`, scoped or not, in the current scope and succeeds with their values, in
    /// input order.
    public static func all<Effects: Sequence>(
        _ effects: Effects,
        concurrency: Concurrency = .sequential
    ) -> ScopedEffect
    where
        Effects.Element: Effectful, Effects.Element.Success: Sendable,
        Success == [Effects.Element.Success], Failure == Effects.Element.Failure,
        Requirements == Effects.Element.Requirements
    {
        ScopedEffect(
            raw: rawAll(effects, concurrency, .default)
                .map(typedArray(Effects.Element.Success.self))
        )
    }
}

/// Runs `effects` as the erased `Effect.all` does.
func rawAll<Effects: Sequence>(
    _ effects: Effects,
    _ concurrency: Concurrency,
    _ mode: RawEffect.AllMode
) -> RawEffect where Effects.Element: Effectful {
    .all(effects.map { $0.eraseToCoreEffect() }, concurrency: concurrency.raw, mode: mode)
}

/// Turns an erased `[Any]` into a typed array, with the defect naming the types on a mismatch.
func typedArray<Element>(_: Element.Type) -> @Sendable (Any) throws -> Any {
    { values in try unbox(values, as: [Any].self).map { try unbox($0, as: Element.self) } }
}

extension Exit {
    /// The exit of a `.result`-mode run, which is a success or holds one typed failure.
    func typedResult() throws(TypeMismatchDefect) -> Result<Success, Failure> {
        switch self {
        case .success(let value): return .success(value)
        case .failure(let cause):
            guard let error = cause.firstError else {
                throw TypeMismatchDefect(expected: Failure.self, actual: Cause<Failure>.self)
            }
            return .failure(error)
        }
    }
}
