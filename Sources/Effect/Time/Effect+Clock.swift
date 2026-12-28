import CoreEffect

// Each time effect comes twice, as the constructors do: an overload that needs no annotation and
// a disfavored one for any failure and requirements, which a contextual type selects.

extension Effect where Success == any Clock, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the fiber's ``Clock``, the value of ``References/Clock``.
    public static var clock: Effect { Effect(raw: currentClock) }
}

extension Effect where Success == Instant, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the current time on the fiber's clock.
    public static var currentTime: Effect { Effect(raw: currentInstant) }
}

extension Effect where Success == Int, Failure == Never, Requirements == NoRequirements {
    /// An effect that succeeds with the current time on the fiber's clock in whole milliseconds
    /// since the Unix epoch.
    public static var currentTimeMilliseconds: Effect { Effect(raw: .currentTimeMilliseconds) }
}

extension Effect where Success == Void, Failure == Never, Requirements == NoRequirements {
    /// An effect that suspends the fiber for `duration` on its clock, then succeeds.
    ///
    /// The sleep is interruptible; interrupting it cancels the clock's timer. A duration of zero
    /// or less on the live clock only yields, as in Effect.
    public static func sleep(for duration: Duration) -> Effect {
        Effect(raw: .sleep(for: duration))
    }
}

extension Effect where Success == any Clock {
    /// An effect that succeeds with the fiber's ``Clock``.
    @_disfavoredOverload
    public static var clock: Effect { Effect(raw: currentClock) }
}

extension Effect where Success == Instant {
    /// An effect that succeeds with the current time on the fiber's clock.
    @_disfavoredOverload
    public static var currentTime: Effect { Effect(raw: currentInstant) }
}

extension Effect where Success == Int {
    /// An effect that succeeds with the current time on the fiber's clock in whole milliseconds
    /// since the Unix epoch.
    @_disfavoredOverload
    public static var currentTimeMilliseconds: Effect { Effect(raw: .currentTimeMilliseconds) }
}

extension Effect where Success == Void {
    /// An effect that suspends the fiber for `duration` on its clock, then succeeds.
    @_disfavoredOverload
    public static func sleep(for duration: Duration) -> Effect {
        Effect(raw: .sleep(for: duration))
    }
}

private var currentClock: RawEffect {
    RawEffect.clock.map { ClockBridge.project(try unbox($0, as: (any CoreEffect.Clock).self)) }
}

private var currentInstant: RawEffect {
    RawEffect.currentTime.map { Instant(raw: try unbox($0, as: CoreEffect.Instant.self)) }
}
