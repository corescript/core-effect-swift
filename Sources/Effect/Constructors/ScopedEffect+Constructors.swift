import CoreEffect

// As on `Effect`: an overload defaulting the unconstrained types to `Never` and
// `NoRequirements`, and a disfavored one for any types.

extension ScopedEffect where Failure == Never, Requirements == NoRequirements {
    /// A scoped effect that succeeds with `value`.
    public static func succeed(_ value: Success) -> ScopedEffect {
        ScopedEffect(raw: .succeed(value))
    }

    /// A scoped effect that runs `body` when it runs and succeeds with its result.
    public static func sync(_ body: @escaping @Sendable () -> Success) -> ScopedEffect {
        ScopedEffect(raw: .sync { body() })
    }
}

extension ScopedEffect where Success == Never, Requirements == NoRequirements {
    /// A scoped effect that fails with the typed error `error`.
    public static func fail(_ error: Failure) -> ScopedEffect {
        ScopedEffect(raw: .fail(error))
    }
}

extension ScopedEffect {
    /// A scoped effect that succeeds with `value`.
    @_disfavoredOverload
    public static func succeed(_ value: Success) -> ScopedEffect {
        ScopedEffect(raw: .succeed(value))
    }

    /// A scoped effect that runs `body` when it runs and succeeds with its result.
    @_disfavoredOverload
    public static func sync(_ body: @escaping @Sendable () -> Success) -> ScopedEffect {
        ScopedEffect(raw: .sync { body() })
    }

    /// A scoped effect that fails with the typed error `error`.
    @_disfavoredOverload
    public static func fail(_ error: Failure) -> ScopedEffect {
        ScopedEffect(raw: .fail(error))
    }

    /// A scoped effect that fails for `cause`.
    public static func failCause(_ cause: Cause<Failure>) -> ScopedEffect {
        ScopedEffect(raw: .failCause(cause.raw))
    }

    /// A scoped effect that fails with the defect `defect`.
    public static func die(_ defect: any Error) -> ScopedEffect {
        ScopedEffect(raw: .die(erasedDefect(defect)))
    }

    /// A scoped effect that builds the scoped effect to run with `body` each time it runs.
    public static func suspend(_ body: @escaping @Sendable () -> ScopedEffect) -> ScopedEffect {
        ScopedEffect(raw: .suspend { body().raw })
    }
}

extension ScopedEffect where Success == Void {
    /// A scoped effect that succeeds with `()`.
    public static var void: ScopedEffect { ScopedEffect(raw: .void) }
}
