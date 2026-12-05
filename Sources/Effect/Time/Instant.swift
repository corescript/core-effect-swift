package import CoreEffect

/// A point in time, measured from the Unix epoch (1970-01-01T00:00:00Z) with the full precision
/// of `Swift.Duration`.
///
/// A ``Clock`` reports the current time as an instant: ``LiveClock`` reads the system's wall
/// clock, and a test clock reports virtual time, which starts at ``epoch``.
public struct Instant: InstantProtocol, Sendable, Hashable, CustomStringConvertible {
    package let raw: CoreEffect.Instant

    package init(raw: CoreEffect.Instant) {
        self.raw = raw
    }

    /// The instant `durationSinceEpoch` after the Unix epoch.
    public init(durationSinceEpoch: Duration) {
        raw = CoreEffect.Instant(durationSinceEpoch: durationSinceEpoch)
    }

    /// The instant `millisecondsSinceEpoch` milliseconds after the Unix epoch.
    public init(millisecondsSinceEpoch: Int) {
        raw = CoreEffect.Instant(millisecondsSinceEpoch: millisecondsSinceEpoch)
    }

    /// The Unix epoch, 1970-01-01T00:00:00Z.
    public static var epoch: Instant { Instant(raw: .epoch) }

    /// The time elapsed since the Unix epoch; negative before it.
    public var durationSinceEpoch: Duration { raw.durationSinceEpoch }

    /// The whole milliseconds since the Unix epoch, rounded down.
    public var millisecondsSinceEpoch: Int { raw.millisecondsSinceEpoch }

    /// The instant `duration` after this one.
    public func advanced(by duration: Duration) -> Instant {
        Instant(raw: raw.advanced(by: duration))
    }

    /// The duration from this instant to `other`; negative when `other` is earlier.
    public func duration(to other: Instant) -> Duration {
        raw.duration(to: other.raw)
    }

    /// Whether `lhs` is earlier than `rhs`.
    public static func < (lhs: Instant, rhs: Instant) -> Bool {
        lhs.raw < rhs.raw
    }

    /// The duration since the epoch, such as `Instant(1.5 seconds since the epoch)`.
    public var description: String { raw.description }
}
