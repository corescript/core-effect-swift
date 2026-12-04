import CoreEffect

// The references the runtime itself reads, under Effect 4's IDs. Each names the runtime's own
// reference, so its default is the runtime's, and each converts between the typed value and the
// erased one the runtime stores. Inside `References`, `Effect::Clock` names the protocol, which
// the key of the same name would otherwise hide.

extension References {
    /// The clock effects read and sleep on; by default ``LiveClock``.
    public enum Clock: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Clock"
        /// The live clock.
        public static var defaultValue: any Effect::Clock { LiveClock() }
    }

    /// Where fibers run their work; by default the global cooperative pool.
    public enum Scheduler: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Scheduler"
        /// A scheduler naming no executor.
        public static var defaultValue: Effect::Scheduler { Effect::Scheduler(executor: nil) }
    }

    /// The generator random effects draw from; by default ``LiveRandom``.
    public enum Random: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Random"
        /// The system generator.
        public static var defaultValue: any Effect::Random { LiveRandom() }
    }

    /// Where log entries go; by default ``DefaultLogger``.
    public enum Logger: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Logger"
        /// The default logger.
        public static var defaultValue: any Effect::Logger { DefaultLogger() }
    }

    /// The least severe level that is logged; by default ``LogLevel/info``.
    public enum MinimumLogLevel: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/References/MinimumLogLevel"
        /// `.info`.
        public static var defaultValue: LogLevel { .info }
    }

    /// The annotations every log entry carries; by default none.
    public enum CurrentLogAnnotations: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/References/CurrentLogAnnotations"
        /// No annotations.
        public static var defaultValue: LogAnnotations { [:] }
    }

    /// The log spans every log entry reports, innermost first; by default none.
    public enum CurrentLogSpans: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/References/CurrentLogSpans"
        /// No spans.
        public static var defaultValue: [LogSpan] { [] }
    }

    /// The tracer spans report to; by default ``NativeTracer``.
    public enum Tracer: ReferenceKey {
        /// The stable ID the value is stored under.
        public static let id = "effect/Tracer"
        /// The native tracer.
        public static var defaultValue: any Effect::Tracer { NativeTracer() }
    }
}

extension References.Clock: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.clock }

    static func erase(_ value: Any) -> Any {
        (value as? any Effect::Clock).map(ClockBridge.erase) ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? any CoreEffect.Clock).map(ClockBridge.project)
    }
}

extension References.Scheduler: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.scheduler }

    static func erase(_ value: Any) -> Any {
        (value as? Effect::Scheduler)?.raw ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? CoreEffect.Scheduler).map { Effect::Scheduler(executor: $0.executor) }
    }
}

extension References.Random: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.random }

    static func erase(_ value: Any) -> Any {
        (value as? any Effect::Random).map(RandomBridge.erase) ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? any CoreEffect.Random).map(RandomBridge.project)
    }
}

extension References.Logger: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.logger }

    static func erase(_ value: Any) -> Any {
        (value as? any Effect::Logger).map(LoggerBridge.erase) ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? any CoreEffect.Logger).map(LoggerBridge.project)
    }
}

extension References.MinimumLogLevel: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.minimumLogLevel }

    static func erase(_ value: Any) -> Any {
        (value as? LogLevel)?.raw ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? CoreEffect.LogLevel).map(LogLevel.init(raw:))
    }
}

extension References.CurrentLogAnnotations: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.currentLogAnnotations }

    static func erase(_ value: Any) -> Any {
        (value as? LogAnnotations)?.erased ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? [String: Any]).map(LogAnnotations.init(erased:))
    }
}

extension References.CurrentLogSpans: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.currentLogSpans }

    static func erase(_ value: Any) -> Any {
        (value as? [LogSpan])?.map(\.raw) ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? [CoreEffect.LogSpan])?.map(LogSpan.init(raw:))
    }
}

extension References.Tracer: RuntimeReferenceKey, ErasedValueBridging {
    static var reference: CoreEffect.Reference { CoreEffect.References.tracer }

    static func erase(_ value: Any) -> Any {
        (value as? any Effect::Tracer).map(TracerBridge.erase) ?? value
    }

    static func project(_ value: Any) -> Any? {
        (value as? any CoreEffect.Tracer).map(TracerBridge.project)
    }
}
