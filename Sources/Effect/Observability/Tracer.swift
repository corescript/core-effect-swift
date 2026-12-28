import CoreEffect

/// The observer of spans, as Effect's `Tracer`: told when each span starts and ends, to export
/// it.
///
/// The fiber's tracer is the value of ``References/Tracer``, by default ``NativeTracer``.
public protocol Tracer: Sendable {
    /// Called when `span` has started, on the fiber that started it.
    func spanStarted(_ span: Span)

    /// Called when `span` has ended, on the fiber that ended it.
    func spanEnded(_ span: Span)
}

/// The default tracer: spans still record their names, attributes, times and exits, but are
/// exported nowhere.
public struct NativeTracer: Tracer {
    /// Creates the default tracer.
    public init() {}

    /// Does nothing.
    public func spanStarted(_ span: Span) {}

    /// Does nothing.
    public func spanEnded(_ span: Span) {}
}

/// Converts tracers between the typed and the erased protocol, so that a tracer converted one
/// way and back is the tracer it started as.
enum TracerBridge {
    static func erase(_ tracer: any Tracer) -> any CoreEffect.Tracer {
        if let view = tracer as? CoreTracerView { return view.coreTracer }
        if tracer is NativeTracer { return CoreEffect.NativeTracer() }
        return ErasedTracer(tracer: tracer)
    }

    static func project(_ tracer: any CoreEffect.Tracer) -> any Tracer {
        if let erased = tracer as? ErasedTracer { return erased.tracer }
        if tracer is CoreEffect.NativeTracer { return NativeTracer() }
        return CoreTracerView(coreTracer: tracer)
    }
}

/// An erased tracer as a typed one.
private struct CoreTracerView: Tracer {
    let coreTracer: any CoreEffect.Tracer

    func spanStarted(_ span: Span) { coreTracer.spanStarted(span.raw) }
    func spanEnded(_ span: Span) { coreTracer.spanEnded(span.raw) }
}

/// A typed tracer as an erased one.
private struct ErasedTracer: CoreEffect.Tracer {
    let tracer: any Tracer

    func spanStarted(_ span: CoreEffect.Span) { tracer.spanStarted(Span(raw: span)) }
    func spanEnded(_ span: CoreEffect.Span) { tracer.spanEnded(Span(raw: span)) }
}
