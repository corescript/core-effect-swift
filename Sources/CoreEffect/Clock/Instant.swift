/// A point in time, measured from the Unix epoch (1970-01-01T00:00:00Z) with the full precision
/// of `Swift.Duration`.
///
/// Clocks report the current time as an instant: the live clock reads the system's wall clock,
/// and a test clock reports virtual time, which starts at ``epoch``.
public struct Instant: InstantProtocol, Sendable, Hashable, CustomStringConvertible {
    /// The time elapsed since the Unix epoch; negative before it.
    public let durationSinceEpoch: Duration

    /// The instant `durationSinceEpoch` after the Unix epoch.
    public init(durationSinceEpoch: Duration) {
        self.durationSinceEpoch = durationSinceEpoch
    }

    /// The instant `millisecondsSinceEpoch` milliseconds after the Unix epoch.
    public init(millisecondsSinceEpoch: Int) {
        durationSinceEpoch = .milliseconds(millisecondsSinceEpoch)
    }

    /// The Unix epoch, 1970-01-01T00:00:00Z.
    public static let epoch = Instant(durationSinceEpoch: .zero)

    /// The whole milliseconds since the Unix epoch, rounded down.
    public var millisecondsSinceEpoch: Int {
        let (seconds, attoseconds) = durationSinceEpoch.components
        let attosecondsPerMillisecond: Int64 = 1_000_000_000_000_000
        var milliseconds = attoseconds / attosecondsPerMillisecond
        if attoseconds % attosecondsPerMillisecond < 0 { milliseconds -= 1 }
        return Int(seconds * 1000 + milliseconds)
    }

    /// The instant `duration` after this one.
    public func advanced(by duration: Duration) -> Instant {
        Instant(durationSinceEpoch: durationSinceEpoch + duration)
    }

    /// The duration from this instant to `other`; negative when `other` is earlier.
    public func duration(to other: Instant) -> Duration {
        other.durationSinceEpoch - durationSinceEpoch
    }

    /// Whether `lhs` is earlier than `rhs`.
    public static func < (lhs: Instant, rhs: Instant) -> Bool {
        lhs.durationSinceEpoch < rhs.durationSinceEpoch
    }

    /// The duration since the epoch, such as `Instant(1.5 seconds since the epoch)`.
    public var description: String {
        "Instant(\(durationSinceEpoch) since the epoch)"
    }
}
