package import CoreEffect

/// One entry a ``Logger`` receives: what an effect logged, with the fiber's log annotations and
/// spans at that moment.
public struct LogEntry: Sendable, CustomStringConvertible {
    package let raw: CoreEffect.LogEntry

    package init(raw: CoreEffect.LogEntry) {
        self.raw = raw
    }

    /// An entry of `messages` at `level`.
    public init(
        level: LogLevel,
        messages: [any Sendable],
        cause: Cause<any Error> = .empty,
        annotations: LogAnnotations = [:],
        spans: [LogSpan] = [],
        fiberID: Int,
        timestamp: Instant
    ) {
        raw = CoreEffect.LogEntry(
            level: level.raw,
            messages: messages,
            cause: cause.raw,
            annotations: annotations.erased,
            spans: spans.map(\.raw),
            fiberID: fiberID,
            timestamp: timestamp.raw
        )
    }

    /// The entry's severity.
    public var level: LogLevel { LogLevel(raw: raw.level) }

    /// The logged values, in order, without the causes among them.
    public var messages: [Any] { raw.messages }

    /// The logged values as text, separated by spaces.
    public var message: String { raw.message }

    /// The cause logged with the entry; empty when none was.
    public var cause: Cause<any Error> { Cause(raw: raw.cause) }

    /// The fiber's log annotations.
    public var annotations: LogAnnotations { LogAnnotations(erased: raw.annotations) }

    /// The fiber's log spans, innermost first.
    public var spans: [LogSpan] { raw.spans.map(LogSpan.init(raw:)) }

    /// The ID of the fiber that logged.
    public var fiberID: Int { raw.fiberID }

    /// When the entry was logged, on the fiber's clock.
    public var timestamp: Instant { Instant(raw: raw.timestamp) }

    /// The entry as one logfmt line, as Effect's `formatLogFmt` writes it:
    /// `timestamp=… level=INFO fiber=#1 message=… cause=… span=12ms key=value`.
    public var description: String { raw.description }
}

/// A labelled region of time that log entries report, as Effect's log spans.
public struct LogSpan: Sendable, Hashable {
    /// The span's label.
    public let label: String
    /// When the span started, on the fiber's clock.
    public let start: Instant

    /// A span labelled `label` that started at `start`.
    public init(label: String, start: Instant) {
        self.label = label
        self.start = start
    }

    init(raw: CoreEffect.LogSpan) {
        self.init(label: raw.label, start: Instant(raw: raw.start))
    }

    var raw: CoreEffect.LogSpan {
        CoreEffect.LogSpan(label: label, start: start.raw)
    }
}

/// The annotations of log entries: values under string keys, such as a request ID.
///
/// It is the value of ``References/CurrentLogAnnotations``, and every entry carries the fiber's.
/// Values are stored as given; read one back with a cast, such as `annotations["user"] as?
/// String`.
public struct LogAnnotations: Sendable, ExpressibleByDictionaryLiteral {
    private let values: [String: Box]

    /// Annotations holding `values`.
    public init(_ values: [String: any Sendable] = [:]) {
        self.values = values.mapValues(Box.init)
    }

    /// Annotations holding each key-value pair; a repeated key keeps its last value.
    public init(dictionaryLiteral elements: (String, any Sendable)...) {
        values = Dictionary(elements.map { ($0, Box($1)) }) { _, last in last }
    }

    init(erased: [String: Any]) {
        values = erased.mapValues(Box.init)
    }

    /// Whether no value is annotated.
    public var isEmpty: Bool { values.isEmpty }

    /// The keys of every annotated value, sorted.
    public var keys: [String] { values.keys.sorted() }

    /// The value annotated under `key`, if any.
    public subscript(key: String) -> Any? { values[key]?.value }

    var erased: [String: Any] { values.mapValues(\.value) }
}
