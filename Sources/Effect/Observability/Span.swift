import CoreEffect

/// A traced region of a program, as Effect's `Span`: a name, a parent, attributes, and the time
/// and outcome it ended with.
///
/// ``Effectful/withSpan(_:attributes:fileID:line:)`` starts one around an effect and ends it with
/// the effect's exit. A span records itself whatever the ``Tracer``; the tracer is told when
/// spans start and end, to export them. Once ended, a span ignores further changes. Two `Span`
/// values are equal when they are the same span.
public struct Span: Sendable, Hashable, CustomStringConvertible {
    let raw: CoreEffect.Span

    init(raw: CoreEffect.Span) {
        self.raw = raw
    }

    /// The span's name.
    public var name: String { raw.name }

    /// The ID of this span, 16 hexadecimal digits.
    public var spanID: String { raw.spanID }

    /// The ID of the trace the span belongs to, 32 hexadecimal digits, shared with its parent.
    public var traceID: String { raw.traceID }

    /// The enclosing span, if any.
    public var parent: Span? { raw.parent.map(Span.init(raw:)) }

    /// Where the span was opened in source code, if known.
    public var location: SourceLocation? { raw.location.map(SourceLocation.init(raw:)) }

    /// When the span started, on the fiber's clock.
    public var startTime: Instant { Instant(raw: raw.startTime) }

    /// The span's attributes.
    public var attributes: [String: Any] { raw.attributes }

    /// Sets the attribute `key` to `value`, unless the span has ended.
    public func setAttribute(_ key: String, _ value: any Sendable) {
        raw.setAttribute(key, value)
    }

    /// When the span ended, or `nil` while it is open.
    public var endTime: Instant? { raw.endTime.map(Instant.init(raw:)) }

    /// How the traced effect ended, or `nil` while the span is open.
    public var exit: Exit<Any, any Error>? { raw.exit.map(Exit.init(raw:)) }

    /// The span and its ancestors, innermost first, such as
    /// `at fetch (Shop/Cart.swift:12), at checkout (Shop/Cart.swift:30)`.
    public var description: String { raw.description }

    /// Whether `lhs` and `rhs` are the same span.
    public static func == (lhs: Span, rhs: Span) -> Bool {
        lhs.raw === rhs.raw
    }

    /// Hashes the span's identity.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(raw))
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

    init(raw: CoreEffect.SourceLocation) {
        self.init(fileID: raw.fileID, line: raw.line)
    }

    var raw: CoreEffect.SourceLocation {
        CoreEffect.SourceLocation(fileID: fileID, line: line)
    }

    /// `fileID:line`.
    public var description: String { raw.description }
}
