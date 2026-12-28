import CoreEffect

extension Effect {
    /// Acquires a resource uninterruptibly, uses it, and releases it however the use ends.
    ///
    /// `use` runs interruptibly unless the caller is uninterruptible; `release` receives the
    /// resource and the use's ``Exit`` and always runs, uninterruptibly, once `acquire`
    /// succeeded.
    public static func acquireUseRelease<Resource>(
        acquire: Effect<Resource, Failure, Requirements>,
        release:
            @escaping @Sendable (Resource, Exit<Success, Failure>) -> Effect<
                Void, Never, Requirements
            >,
        use: @escaping @Sendable (Resource) -> Effect
    ) -> Effect {
        Effect(
            raw: .acquireUseRelease(
                acquire: acquire.raw,
                release: { resource, exit in
                    release(try unbox(resource, as: Resource.self), Exit(raw: exit)).raw
                },
                use: { resource in use(try unbox(resource, as: Resource.self)).raw }
            )
        )
    }

    /// Acquires a resource uninterruptibly and adds its release to the current scope.
    ///
    /// `release` receives the resource and the exit the scope closes with, and runs with the
    /// context the resource was acquired in.
    public static func acquireRelease(
        acquire: Effect,
        release:
            @escaping @Sendable (Success, Exit<Any, any Error>) -> Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(
            raw: .acquireRelease(acquire: acquire.raw) { resource, exit in
                release(try unbox(resource, as: Success.self), Exit(raw: exit)).raw
            }
        )
    }

    /// Runs the scoped effect in a new scope and closes the scope with the effect's exit, which
    /// runs the finalizers the effect added.
    public static func scoped<Body: Effectful>(_ effect: Body) -> Effect
    where
        Body.ScopeKind == Scoped, Success == Body.Success, Failure == Body.Failure,
        Requirements == Body.Requirements
    {
        Effect(raw: .scoped(effect.eraseToCoreEffect()))
    }

    /// Runs an effect that needs the current scope as a service in a new scope, as
    /// the other `scoped(_:)` does.
    public static func scoped(_ effect: Effect<Success, Failure, any ProvidesScope>) -> Effect
    where Requirements == NoRequirements {
        Effect(raw: .scoped(effect.raw))
    }
}

extension Effect where Success == Void, Failure == Never {
    /// A scoped effect that adds `finalizer` to the current scope; it runs with the context it
    /// was added in.
    public static func addFinalizer(
        _ finalizer: Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Void, Never, Requirements> {
        ScopedEffect(raw: .addFinalizer { _ in finalizer.raw })
    }

    /// A scoped effect that adds the finalizer `finalizer` builds from the exit the current scope
    /// closes with.
    public static func addFinalizerExit(
        _ finalizer: @escaping @Sendable (Exit<Any, any Error>) -> Effect<Void, Never, Requirements>
    ) -> ScopedEffect<Void, Never, Requirements> {
        ScopedEffect(raw: .addFinalizer { exit in finalizer(Exit(raw: exit)).raw })
    }
}

extension ScopedEffect
where
    Success == CloseableScope, Failure == Never,
    Requirements == NoRequirements
{
    /// A scoped effect that succeeds with the scope it runs in.
    public static var scope: ScopedEffect {
        ScopedEffect(
            raw: RawEffect.scope.map { CloseableScope(raw: try unbox($0, as: RawScope.self)) }
        )
    }
}
