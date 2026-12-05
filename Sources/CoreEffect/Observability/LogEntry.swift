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
}

/// One entry a logger receives: what an effect logged, with the fiber's log annotations and
/// spans at that moment.
public struct LogEntry: Sendable {
    /// The entry's severity.
    public let level: LogLevel
    private let boxedMessages: [Box]
    /// The cause logged with the entry; empty when none was.
    public let cause: Cause
    private let boxedAnnotations: [String: Box]
    /// The fiber's log spans, innermost first.
    public let spans: [LogSpan]
    /// The ID of the fiber that logged.
    public let fiberID: Int
    /// When the entry was logged, on the fiber's clock.
    public let timestamp: Instant

    /// An entry of `messages` at `level`.
    public init(
        level: LogLevel,
        messages: [Any],
        cause: Cause = .empty,
        annotations: [String: Any] = [:],
        spans: [LogSpan] = [],
        fiberID: Int,
        timestamp: Instant
    ) {
        self.level = level
        boxedMessages = messages.map(Box.init)
        self.cause = cause
        boxedAnnotations = annotations.mapValues(Box.init)
        self.spans = spans
        self.fiberID = fiberID
        self.timestamp = timestamp
    }

    /// The logged values, in order, without the causes among them.
    public var messages: [Any] { boxedMessages.map(\.value) }

    /// The logged values as text, separated by spaces.
    public var message: String {
        boxedMessages.map { LogEntry.text($0.value) }.joined(separator: " ")
    }

    /// The fiber's log annotations.
    public var annotations: [String: Any] { boxedAnnotations.mapValues(\.value) }

    static func text(_ value: Any) -> String {
        value as? String ?? String(describing: value)
    }
}

extension LogEntry: CustomStringConvertible {
    /// The entry as one logfmt line, as Effect's `formatLogFmt` writes it:
    /// `timestamp=… level=INFO fiber=#1 message=… cause=… span=12ms key=value`.
    public var description: String {
        var line = LogEntry.field("timestamp", timestamp.iso8601)
        line += " " + LogEntry.field("level", level.description)
        line += " " + LogEntry.field("fiber", "#\(fiberID)")
        for message in boxedMessages {
            line += " " + LogEntry.field("message", LogEntry.text(message.value))
        }
        if !cause.isEmpty {
            line += " " + LogEntry.field("cause", cause.formattedDescription())
        }
        for span in spans {
            let elapsed = span.start.duration(to: timestamp)
            let milliseconds = Instant(durationSinceEpoch: elapsed).millisecondsSinceEpoch
            line += " \(LogEntry.label(span.label))=\(milliseconds)ms"
        }
        for key in boxedAnnotations.keys.sorted() {
            line += " " + LogEntry.field(key, LogEntry.text(boxedAnnotations[key]!.value))
        }
        return line
    }

    private static func field(_ label: String, _ value: String) -> String {
        "\(self.label(label))=\(quoted(value))"
    }

    private static func label(_ label: String) -> String {
        String(label.map { $0.isWhitespace || $0 == "=" || $0 == "\"" ? "_" : $0 })
    }

    /// The value as is when it holds no space, quote or equals sign, otherwise as a JSON string.
    private static func quoted(_ value: String) -> String {
        guard value.contains(where: { $0.isWhitespace || $0 == "\"" || $0 == "=" }) else {
            return value
        }
        var quoted = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": quoted += "\\\""
            case "\\": quoted += "\\\\"
            case "\n": quoted += "\\n"
            case "\r": quoted += "\\r"
            case "\t": quoted += "\\t"
            case _ where scalar.value < 0x20:
                quoted +=
                    "\\u" + String(repeating: "0", count: 4 - String(scalar.value, radix: 16).count)
                    + String(scalar.value, radix: 16)
            default: quoted.unicodeScalars.append(scalar)
            }
        }
        return quoted + "\""
    }
}
