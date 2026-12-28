import Synchronization

/// A traced region of a program, as Effect's `Span`: a name, a parent, attributes, and the
/// time and outcome it ended with.
///
/// ``Effect/withSpan(_:attributes:location:)`` starts one around an effect and ends it with the
/// effect's exit. A span records itself whatever the ``Tracer``; the tracer is told when spans
/// start and end, to export them. Once ended, a span ignores further changes.
public final class Span: Sendable, CustomStringConvertible {
    /// The context ID the current span is stored under, as Effect's `ParentSpan` service.
    public static let currentID = "effect/ParentSpan"

    /// The cause annotation key under which a failure records the innermost span it crossed.
    public static let causeAnnotationKey = "effect/Tracer/Span"

    /// The span's name.
    public let name: String
    /// The ID of this span, 16 hexadecimal digits.
    public let spanID: String
    /// The ID of the trace the span belongs to, 32 hexadecimal digits, shared with its parent.
    public let traceID: String
    /// The enclosing span, if any.
    public let parent: Span?
    /// Where the span was opened in source code, if known.
    public let location: SourceLocation?
    /// When the span started, on the fiber's clock.
    public let startTime: Instant
    private let state: Mutex<State>

    private struct State {
        var attributes: [String: Box]
        var end: (time: Instant, exit: Exit)?
    }

    /// A span named `name` under `parent`, started at `startTime`.
    public init(
        name: String,
        parent: Span?,
        attributes: [String: Any] = [:],
        location: SourceLocation? = nil,
        startTime: Instant
    ) {
        self.name = name
        self.parent = parent
        self.location = location
        self.startTime = startTime
        spanID = Span.randomHex(digits: 16)
        traceID = parent?.traceID ?? Span.randomHex(digits: 32)
        state = Mutex(State(attributes: attributes.mapValues(Box.init)))
    }

    /// The span's attributes.
    public var attributes: [String: Any] {
        state.withLock { $0.attributes.mapValues(\.value) }
    }

    /// Sets the attribute `key` to `value`, unless the span has ended.
    public func setAttribute(_ key: String, _ value: Any) {
        let value = Box(value)
        state.withLock { state in
            guard state.end == nil else { return }
            state.attributes[key] = value
        }
    }

    /// When the span ended, or `nil` while it is open.
    public var endTime: Instant? {
        state.withLock { $0.end?.time }
    }

    /// The exit of the effect the span traced, or `nil` while it is open.
    public var exit: Exit? {
        state.withLock { $0.end?.exit }
    }

    /// Ends the span at `time` with `exit`; returns `false`, changing nothing, when it had
    /// already ended.
    @discardableResult
    public func end(at time: Instant, exit: Exit) -> Bool {
        state.withLock { state in
            guard state.end == nil else { return false }
            state.end = (time, exit)
            return true
        }
    }

    /// The span and its ancestors, innermost first, such as
    /// `at fetch (Shop/Cart.swift:12), at checkout (Shop/Cart.swift:30)`.
    public var description: String {
        var frames: [String] = []
        var current: Span? = self
        while let span = current {
            frames.append("at \(span.name)" + (span.location.map { " (\($0))" } ?? ""))
            current = span.parent
        }
        return frames.joined(separator: ", ")
    }

    private static func randomHex(digits: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        let hex = Array("0123456789abcdef")
        return String((0..<digits).map { _ in hex[Int(generator.next() % 16)] })
    }
}

/// A position in source code: a file ID, as `#fileID` gives it, and a line.
public struct SourceLocation: Sendable, Hashable, CustomStringConvertible {
    /// The file, as `Module/File.swift`.
    public let fileID: String
    /// The line, from 1.
    public let line: Int

    /// The position `line` of `fileID`.
    public init(fileID: String, line: Int) {
        self.fileID = fileID
        self.line = line
    }

    /// `fileID:line`.
    public var description: String {
        "\(fileID):\(line)"
    }
}
