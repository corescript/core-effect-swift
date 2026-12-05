import CoreEffect

/// The built-in references, as in Effect 4; reading one needs no service.
public enum References {
    /// The limit ``Concurrency/inherit`` resolves to; by default ``Concurrency/unbounded``.
    public enum CurrentConcurrency: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/References/CurrentConcurrency"
        /// Unbounded.
        public static var defaultValue: Concurrency { .unbounded }
    }

    /// How many instructions a fiber runs before it yields its thread; by default 2048.
    public enum MaxOpsBeforeYield: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Scheduler/MaxOpsBeforeYield"
        /// 2048, as in Effect.
        public static var defaultValue: Int { 2048 }
    }
}

extension References.CurrentConcurrency: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.currentConcurrency }

    static func erase(_ value: Any) -> Any {
        (value as? Concurrency)?.raw ?? value
    }

    static func project(_ value: Any) -> Any? {
        guard let raw = try? unbox(value, as: CoreEffect.Concurrency.self) else { return nil }
        return Concurrency(raw: raw)
    }
}

extension References.MaxOpsBeforeYield: RuntimeReferenceKey {
    static var reference: CoreEffect.Reference { CoreEffect.References.maxOpsBeforeYield }
}
