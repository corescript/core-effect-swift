extension Effect {
    /// An effect that succeeds with the current ``Scope``, and dies with a
    /// ``MissingServiceDefect`` outside one.
    public static var scope: Effect {
        .service(Scope.id)
    }

    /// Runs `effect` with a new scope as the current scope, then closes that scope with the
    /// effect's exit.
    public static func scoped(_ effect: Effect) -> Effect {
        .suspend {
            let scope = Scope()
            return effect.providingService(Scope.id, scope).onExit { exit in scope.close(exit) }
        }
    }

    /// Acquires a resource uninterruptibly and adds its release to the current scope; succeeds
    /// with the resource.
    ///
    /// `release` receives the resource and the exit the scope closes with, and runs with the
    /// context the resource was acquired in.
    public static func acquireRelease(
        acquire: Effect,
        release: @escaping @Sendable (Any, Exit) throws -> Effect
    ) -> Effect {
        .uninterruptibleMask { _ in
            .withScope { scope, loop in
                let context = loop.context
                return acquire.tap { resource in
                    let resource = Box(resource)
                    return scope.addFinalizerExit { exit in
                        try release(resource.value, exit).providingContext(context)
                    }
                }
            }
        }
    }

    /// Adds the finalizer `finalizer` builds from the closing exit to the current scope; it runs
    /// with the context it was added in.
    public static func addFinalizer(_ finalizer: @escaping @Sendable (Exit) throws -> Effect)
        -> Effect
    {
        .withScope { scope, loop in
            let context = loop.context
            return scope.addFinalizerExit { exit in try finalizer(exit).providingContext(context) }
        }
    }

    /// Runs the effect `body` builds from the current scope and the fiber's loop; dies outside a
    /// scope.
    static func withScope(_ body: @escaping @Sendable (Scope, FiberLoop) throws -> Effect)
        -> Effect
    {
        Effect(
            .withLoop { loop in
                guard let scope = loop.context[Scope.id] as? Scope else {
                    return .die(MissingServiceDefect(id: Scope.id))
                }
                return try body(scope, loop)
            }
        )
    }
}
