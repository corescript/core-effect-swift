import CoreEffect

extension Effectful {
    func rawWithSpan(
        _ name: String,
        attributes: [String: any Sendable],
        location: SourceLocation?
    ) -> RawEffect {
        eraseToCoreEffect().withSpan(name, attributes: attributes, location: location?.raw)
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect in a new span named `name`, a child of the current span, opened at
    /// `fileID` and `line`.
    ///
    /// See ``withSpan(_:attributes:location:)``.
    public func withSpan(
        _ name: String,
        attributes: [String: any Sendable] = [:],
        fileID: String = #fileID,
        line: Int = #line
    ) -> Effect<Success, Failure, Requirements> {
        Effect(
            raw: rawWithSpan(
                name,
                attributes: attributes,
                location: SourceLocation(fileID: fileID, line: line)
            )
        )
    }

    /// Runs the effect in a new span named `name`, a child of the current span, carrying
    /// `attributes` and opened at `location`.
    ///
    /// The span starts now on the fiber's clock and ends with the effect's exit, however it
    /// ends, interruption included; the fiber's ``Tracer`` is told of both. Inside, the span is
    /// the current span. A failure that leaves the span carries it, with its ancestors, as a
    /// cause annotation, so ``Cause/formattedDescription()`` shows where it failed; the
    /// innermost span a failure crosses is the one recorded.
    public func withSpan(
        _ name: String,
        attributes: [String: any Sendable] = [:],
        location: SourceLocation?
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: rawWithSpan(name, attributes: attributes, location: location))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect in a new span named `name`, a child of the current span, opened at
    /// `fileID` and `line`.
    public func withSpan(
        _ name: String,
        attributes: [String: any Sendable] = [:],
        fileID: String = #fileID,
        line: Int = #line
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(
            raw: rawWithSpan(
                name,
                attributes: attributes,
                location: SourceLocation(fileID: fileID, line: line)
            )
        )
    }

    /// Runs the scoped effect in a new span named `name`, a child of the current span, carrying
    /// `attributes` and opened at `location`.
    public func withSpan(
        _ name: String,
        attributes: [String: any Sendable] = [:],
        location: SourceLocation?
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: rawWithSpan(name, attributes: attributes, location: location))
    }
}

extension Effect where Success == Span?, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the current ``Span``, or `nil` outside any span.
    public static var currentSpan: Effect { Effect(raw: currentSpanEffect) }
}

extension Effect where Success == Void, Failure == Never, Requirements == NoRequirements {
    /// An effect that sets the attribute `key` of the current span to `value`; outside any span
    /// it does nothing.
    public static func annotateCurrentSpan(_ key: String, _ value: any Sendable) -> Effect {
        Effect(raw: .annotateCurrentSpan(key, value))
    }
}

extension Effect where Success == Span? {
    /// An effect that succeeds with the current ``Span``, or `nil` outside any span.
    @_disfavoredOverload
    public static var currentSpan: Effect { Effect(raw: currentSpanEffect) }
}

extension Effect where Success == Void {
    /// An effect that sets the attribute `key` of the current span to `value`.
    @_disfavoredOverload
    public static func annotateCurrentSpan(_ key: String, _ value: any Sendable) -> Effect {
        Effect(raw: .annotateCurrentSpan(key, value))
    }
}

private var currentSpanEffect: RawEffect {
    RawEffect.currentSpan.map { value in
        try unbox(value, as: CoreEffect.Span?.self).map(Span.init(raw:)) as Any
    }
}
