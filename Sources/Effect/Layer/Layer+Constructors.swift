import CoreEffect

extension Layer {
    /// A layer that calls `make` when it builds and provides the service it returns under `key`.
    ///
    /// The layer is shared by identity: within one build, `make` runs once however many
    /// dependents use the layer.
    public static func sync<Key: ServiceKey>(
        _ key: Key.Type,
        _ make: @escaping @Sendable () -> Key.Service
    ) -> Layer where Out == Key.Requirement, Failure == Never, In == NoRequirements {
        Layer(raw: .sync(Key.id) { erasedValue(make(), for: key) })
    }

    /// A layer that runs `effect` when it builds and provides no services.
    ///
    /// The effect runs in the layer's scope, so a scoped effect's resources are released when
    /// the scope that built the layer closes.
    public static func discarding(_ effect: some Effectful<Void, Failure, In>) -> Layer
    where Out == NoRequirements {
        Layer(raw: .discarding(effect.eraseToCoreEffect()))
    }
}

extension Layer where Out == NoRequirements, Failure == Never, In == NoRequirements {
    /// The layer that provides nothing and needs nothing.
    public static var empty: Layer { Layer(raw: .empty) }
}
