extension Effect {
    /// An effect that succeeds with `value`.
    public static func succeed(_ value: Any) -> Effect {
        Effect(.succeed(Box(value)))
    }

    /// An effect that succeeds with no meaningful value (`()`).
    public static let void = Effect(.succeed(.void))

    /// An effect that fails with the typed error `error`.
    public static func fail(_ error: Any) -> Effect {
        Effect(.failCause(.failure(error)))
    }

    /// An effect that fails for `cause`.
    public static func failCause(_ cause: Cause) -> Effect {
        Effect(.failCause(cause))
    }

    /// An effect that fails with the defect `defect`.
    public static func die(_ defect: Any) -> Effect {
        Effect(.failCause(.defect(defect)))
    }

    /// An effect that interrupts the fiber running it, as that fiber.
    ///
    /// The interruption is an ordinary failure: ``catchCause(_:)`` and ``exit`` see it.
    public static var interrupt: Effect {
        .withFiber { fiber in .failCause(.interruption(fiberID: fiber.id)) }
    }

    /// An effect that never completes; only interruption ends it.
    public static let never = Effect.callback { _ in nil }

    /// An effect that ends as `exit` did.
    public init(exit: Exit) {
        switch exit {
        case .success(let value): self.init(.succeed(value))
        case .failure(let cause): self.init(.failCause(cause))
        }
    }

    /// An effect that runs `body` when it runs and succeeds with its result.
    ///
    /// An error `body` throws is a defect, as an exception in Effect's `sync` is.
    public static func sync(_ body: @escaping @Sendable () throws -> Any) -> Effect {
        Effect(.sync(body))
    }

    /// An effect that runs `body` and succeeds with its result, or fails with the error it throws
    /// as a typed failure.
    public static func `try`(_ body: @escaping @Sendable () throws -> Any) -> Effect {
        Effect(.attempt(body))
    }

    /// An effect that builds the effect to run with `body` each time it runs.
    public static func suspend(_ body: @escaping @Sendable () throws -> Effect) -> Effect {
        Effect(.suspend(body))
    }

    /// An effect that runs the effect `body` builds from the fiber running it.
    public static func withFiber(_ body: @escaping @Sendable (Fiber) throws -> Effect) -> Effect {
        Effect(.withLoop { loop in try body(loop.fiber) })
    }

    /// An effect that succeeds with the ID of the fiber running it.
    public static var fiberID: Effect {
        .withFiber { fiber in .succeed(fiber.id) }
    }

    /// An effect that gives up the fiber's thread once, letting other work run, then succeeds.
    public static let yieldNow = Effect(.yieldNow)

    /// An effect that drives a generator, running each effect it yields and resuming it with
    /// that effect's value, and succeeds with the value the generator returns.
    ///
    /// The generator is created anew each time the effect runs, and stepped synchronously inside
    /// the fiber's run loop. If a yielded effect fails or the fiber is interrupted, the run loop
    /// calls `return` so the generator's `finally` blocks run, uninterruptibly, before the cause
    /// propagates; an effect yielded during that unwinding runs first. An error the generator
    /// throws is a defect.
    public static func gen(
        _ makeGenerator: @escaping @Sendable () throws -> any Generator<Effect, Any, Any>
    ) -> Effect {
        Effect(.generator(makeGenerator))
    }
}
