package import CoreEffect

/// A source of time that effects read and sleep on, as Effect's `Clock` service.
///
/// The fiber's clock is the value of ``References/Clock``: ``LiveClock`` by default, a test clock
/// under `EffectTesting`. Every time operation, ``Effect/sleep(for:)``, timeouts, schedules and
/// log timestamps, goes through it, so replacing it controls time everywhere.
///
/// The name shadows the standard library's `Clock` for importers of `Effect`; write
/// `Swift.Clock` for that protocol.
public protocol Clock: Sendable {
    /// The current time, read without suspending.
    var now: Instant { get }

    /// An effect that suspends the fiber for `duration`, then succeeds.
    ///
    /// The sleep must be interruptible, and interrupting it must cancel its timer.
    func sleep(for duration: Duration) -> Effect<Void, Never, NoRequirements>
}

extension Clock {
    /// An effect that succeeds with the clock's current time.
    public var currentTime: Effect<Instant, Never, NoRequirements> {
        .sync { self.now }
    }

    /// An effect that succeeds with the clock's current time in whole milliseconds since the Unix
    /// epoch.
    public var currentTimeMilliseconds: Effect<Int, Never, NoRequirements> {
        .sync { self.now.millisecondsSinceEpoch }
    }
}

/// The system's clock: the time is the wall clock's, and sleeps wait on `ContinuousClock`.
///
/// It is the default value of ``References/Clock``. A sleep of zero or less only yields, as in
/// Effect, and interrupting a sleep cancels its timer.
public struct LiveClock: Clock {
    /// Creates the system clock.
    public init() {}

    /// The wall-clock time now.
    public var now: Instant { Instant(raw: CoreEffect.LiveClock().now) }

    /// An effect that sleeps for `duration` on `ContinuousClock`.
    public func sleep(for duration: Duration) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: CoreEffect.LiveClock().sleep(for: duration))
    }
}

/// A typed clock that runs as an erased clock of its own, such as a test clock wrapping the
/// erased one; the runtime then sees that erased clock itself.
package protocol CoreClockConvertible: Clock {
    /// The erased clock this clock is.
    var coreClock: CoreClock { get }
}

/// An erased clock, named for the package's modules that do not import `CoreEffect`.
package typealias CoreClock = any CoreEffect.Clock

extension LiveClock: CoreClockConvertible {
    package var coreClock: CoreClock { CoreEffect.LiveClock() }
}

/// Converts clocks between the typed and the erased protocol, so that a clock converted one way
/// and back is the clock it started as.
package enum ClockBridge {
    package static func erase(_ clock: any Clock) -> any CoreEffect.Clock {
        (clock as? any CoreClockConvertible)?.coreClock ?? ErasedClock(clock: clock)
    }

    package static func project(_ clock: any CoreEffect.Clock) -> any Clock {
        if let erased = clock as? ErasedClock { return erased.clock }
        if clock is CoreEffect.LiveClock { return LiveClock() }
        return CoreClockView(coreClock: clock)
    }
}

/// An erased clock as a typed one.
private struct CoreClockView: CoreClockConvertible {
    let coreClock: CoreClock

    var now: Instant { Instant(raw: coreClock.now) }

    func sleep(for duration: Duration) -> Effect<Void, Never, NoRequirements> {
        Effect(raw: coreClock.sleep(for: duration))
    }
}

/// A typed clock as an erased one.
private struct ErasedClock: CoreEffect.Clock {
    let clock: any Clock

    var now: CoreEffect.Instant { clock.now.raw }

    func sleep(for duration: Duration) -> CoreEffect.Effect {
        clock.sleep(for: duration).raw
    }
}
