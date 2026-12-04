/// The observer of spans, as Effect's `Tracer`: told when each span starts and ends, to export
/// it.
///
/// The fiber's tracer is the value of ``References/tracer``, by default ``NativeTracer``.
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

extension References {
    /// The tracer spans report to; an `any` ``Tracer``, by default ``NativeTracer``.
    public static let tracer = Reference("effect/Tracer") { NativeTracer() as any Tracer }
}

extension Effect {
    /// Runs this effect in a new span named `name`, a child of the current span, opened at
    /// `fileID` and `line`.
    ///
    /// See ``withSpan(_:attributes:location:)``.
    public func withSpan(
        _ name: String,
        attributes: [String: Any] = [:],
        fileID: String = #fileID,
        line: Int = #line
    ) -> Effect {
        withSpan(name, attributes: attributes, location: SourceLocation(fileID: fileID, line: line))
    }

    /// Runs this effect in a new span named `name`, a child of the current span, carrying
    /// `attributes` and opened at `location`.
    ///
    /// The span starts now on the fiber's clock and ends with the effect's exit, however it
    /// ends; the fiber's ``Tracer`` is told of both. Inside, the span is the current span. A
    /// failure that leaves the span carries it, with its ancestors, as the cause annotation
    /// ``Span/causeAnnotationKey``, so `Cause.formattedDescription()` shows where it failed;
    /// the innermost span a failure crosses is the one recorded.
    public func withSpan(
        _ name: String,
        attributes: [String: Any] = [:],
        location: SourceLocation?
    ) -> Effect {
        let effect = self
        let attributes = attributes.mapValues(Box.init)
        return .uninterruptibleMask { restore in
            Effect(
                .withLoop { loop in
                    let clock = loop.clock
                    let tracer = loop.context[References.tracer] as? any Tracer ?? NativeTracer()
                    let span = Span(
                        name: name,
                        parent: loop.context[Span.currentID] as? Span,
                        attributes: attributes.mapValues(\.value),
                        location: location,
                        startTime: clock.now
                    )
                    tracer.spanStarted(span)
                    return restore(effect.providingService(Span.currentID, span))
                        .catchCause { cause in .failCause(cause.annotating(span)) }
                        .onExit { exit in
                            .sync {
                                if span.end(at: clock.now, exit: exit) { tracer.spanEnded(span) }
                                return ()
                            }
                        }
                }
            )
        }
    }

    /// An effect that succeeds with the current ``Span`` as a `Span?`, `nil` outside any span.
    public static var currentSpan: Effect {
        Effect(.withLoop { loop in .succeed(loop.context[Span.currentID] as? Span as Any) })
    }

    /// An effect that sets the attribute `key` of the current span to `value`; outside any span
    /// it does nothing.
    public static func annotateCurrentSpan(_ key: String, _ value: Any) -> Effect {
        let value = Box(value)
        return Effect(
            .withLoop { loop in
                (loop.context[Span.currentID] as? Span)?.setAttribute(key, value.value)
                return .void
            }
        )
    }
}

extension Cause {
    /// The cause annotated with `span`, unless an inner span annotated it already.
    fileprivate func annotating(_ span: Span) -> Cause {
        annotations[Span.causeAnnotationKey] == nil
            ? annotated(with: Span.causeAnnotationKey, span) : self
    }
}
