import CoreEffect

// Each constructor comes twice: an overload whose unconstrained types default to `Never` and
// `NoRequirements`, so `Effect.succeed(1)` needs no annotation, and a disfavored one for any
// types, which a contextual type such as a function's declared result selects.

extension Effect where Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with `value`.
    public static func succeed(_ value: Success) -> Effect {
        Effect(raw: .succeed(value))
    }

    /// An effect that runs `body` when it runs and succeeds with its result.
    public static func sync(_ body: @escaping @Sendable () -> Success) -> Effect {
        Effect(raw: .sync { body() })
    }

    /// An effect that runs `body` and succeeds with its result; an error it throws is a defect.
    public static func tryOrDie(_ body: @escaping @Sendable () throws -> Success) -> Effect {
        Effect(raw: .sync { try body() })
    }
}

extension Effect where Success == Void, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with `()`.
    public static var void: Effect { Effect(raw: .void) }

    /// An effect that gives up the fiber's thread once, letting other work run, then succeeds.
    public static func yield() -> Effect {
        Effect(raw: .yieldNow)
    }
}

extension Effect where Success == Never, Requirements == NoRequirements {
    /// An effect that fails with the typed error `error`.
    public static func fail(_ error: Failure) -> Effect {
        Effect(raw: .fail(error))
    }

    /// An effect that fails for `cause`.
    public static func failCause(_ cause: Cause<Failure>) -> Effect {
        Effect(raw: .failCause(cause.raw))
    }
}

extension Effect where Success == Never, Failure == Never, Requirements == NoRequirements {
    /// An effect that fails with the defect `defect`.
    public static func die(_ defect: any Error) -> Effect {
        Effect(raw: .die(erasedDefect(defect)))
    }

    /// An effect that interrupts the fiber running it, as that fiber.
    public static var interrupt: Effect { Effect(raw: .interrupt) }

    /// An effect that never completes; only interruption ends it.
    public static var never: Effect { Effect(raw: .never) }
}

extension Effect where Success == Int, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the ID of the fiber running it.
    public static var fiberID: Effect { Effect(raw: .fiberID) }
}

extension Effect {
    /// An effect that succeeds with `value`.
    @_disfavoredOverload
    public static func succeed(_ value: Success) -> Effect {
        Effect(raw: .succeed(value))
    }

    /// An effect that runs `body` when it runs and succeeds with its result.
    @_disfavoredOverload
    public static func sync(_ body: @escaping @Sendable () -> Success) -> Effect {
        Effect(raw: .sync { body() })
    }

    /// An effect that runs `body` and succeeds with its result; an error it throws is a defect.
    @_disfavoredOverload
    public static func tryOrDie(_ body: @escaping @Sendable () throws -> Success) -> Effect {
        Effect(raw: .sync { try body() })
    }

    /// An effect that fails with the typed error `error`.
    @_disfavoredOverload
    public static func fail(_ error: Failure) -> Effect {
        Effect(raw: .fail(error))
    }

    /// An effect that fails for `cause`.
    @_disfavoredOverload
    public static func failCause(_ cause: Cause<Failure>) -> Effect {
        Effect(raw: .failCause(cause.raw))
    }

    /// An effect that fails with the defect `defect`.
    @_disfavoredOverload
    public static func die(_ defect: any Error) -> Effect {
        Effect(raw: .die(erasedDefect(defect)))
    }

    /// An effect that interrupts the fiber running it, as that fiber.
    @_disfavoredOverload
    public static var interrupt: Effect { Effect(raw: .interrupt) }

    /// An effect that never completes; only interruption ends it.
    @_disfavoredOverload
    public static var never: Effect { Effect(raw: .never) }

    /// An effect that builds the effect to run with `body` each time it runs.
    public static func suspend(_ body: @escaping @Sendable () -> Effect) -> Effect {
        Effect(raw: .suspend { body().raw })
    }
}

extension Effect where Success == Void {
    /// An effect that succeeds with `()`.
    @_disfavoredOverload
    public static var void: Effect { Effect(raw: .void) }

    /// An effect that gives up the fiber's thread once, letting other work run, then succeeds.
    @_disfavoredOverload
    public static func yield() -> Effect {
        Effect(raw: .yieldNow)
    }
}

extension Effect where Success == Int {
    /// An effect that succeeds with the ID of the fiber running it.
    @_disfavoredOverload
    public static var fiberID: Effect { Effect(raw: .fiberID) }
}
