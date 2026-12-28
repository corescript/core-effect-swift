extension Layer {
    /// A layer that provides `value` as the service with ID `id`.
    ///
    /// It holds a value rather than building one, so it is not memoized.
    public static func succeed(_ id: String, _ value: Any) -> Layer {
        context(Context().adding(id, value))
    }

    /// A layer that provides every value of `fragment`; not memoized.
    public static func context(_ fragment: Context) -> Layer {
        Layer(sharing: .direct) { _, _ in .succeed(fragment) }
    }

    /// The layer that provides nothing.
    public static let empty = context(Context())

    /// A layer that provides the value `make` returns, when the layer builds, as the service with
    /// ID `id`.
    public static func sync(_ id: String, _ make: @escaping @Sendable () throws -> Any) -> Layer {
        .memoized { _, _ in .sync { Context().adding(id, try make()) } }
    }

    /// A layer that runs `effect` when it builds and provides its value as the service with ID
    /// `id`.
    ///
    /// The effect runs with the layer's scope as its current scope, so the resources it acquires
    /// there are released when the layer's scope closes.
    public static func effect(_ id: String, _ effect: Effect) -> Layer {
        scoped(effect.map { Context().adding(id, $0) })
    }

    /// A layer that runs `effect` when it builds, as ``effect(_:_:)`` does, and provides nothing.
    public static func discarding(_ effect: Effect) -> Layer {
        scoped(effect.as(Context()))
    }

    private static func scoped(_ effect: Effect) -> Layer {
        .memoized { _, scope in effect.providingService(Scope.id, scope) }
    }

    /// A layer that builds the layer `make` returns, calling `make` each time it builds.
    public static func suspend(_ make: @escaping @Sendable () throws -> Layer) -> Layer {
        .memoized { memoMap, scope in try make().build(with: memoMap, in: scope) }
    }
}
