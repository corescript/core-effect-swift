package import CoreEffectTesting
public import Effect

/// A clock on virtual time, which moves only when a test moves it, as Effect's `TestClock`.
///
/// Sleeping on it registers a sleeper at a virtual deadline and suspends until the clock wakes
/// it. ``advance(by:)`` and ``setTime(to:)`` first let every fiber of the test runtime settle,
/// then wake the due sleepers one at a time in deadline order, ties in registration order,
/// letting the fibers settle again after each, so chained sleeps and schedules fire at their
/// exact virtual ticks; then they set the time and let the fibers settle once more. While a woken
/// fiber runs, the time reads as its sleeper's deadline. An interrupted sleep leaves the clock at
/// once, so it is never woken.
///
/// ``runEffectTest(_:)`` runs every effect with a fresh test clock starting at the epoch.
public final class TestClock: Clock {
    package let raw: CoreEffectTesting.TestClock

    package init(raw: CoreEffectTesting.TestClock) {
        self.raw = raw
    }

    /// A clock reading `initialTime`, with no sleepers, whose ``withLive(_:)`` escapes to
    /// `liveClock`.
    public convenience init(initialTime: Instant = .epoch, liveClock: any Clock = LiveClock()) {
        self.init(
            raw: CoreEffectTesting.TestClock(
                initialTime: initialTime.raw,
                liveClock: ClockBridge.erase(liveClock)
            )
        )
    }

    /// The clock ``withLive(_:)`` runs effects on.
    public var liveClock: any Clock { ClockBridge.project(raw.liveClock) }

    /// The clock's current virtual time.
    public var now: Instant { Instant(raw: raw.now) }

    /// The deadlines of the fibers asleep on the clock, soonest first.
    public var pendingDeadlines: [Instant] { raw.pendingDeadlines.map(Instant.init(raw:)) }

    /// An effect that suspends until the clock reaches its current time plus `duration`; a
    /// duration of zero or less completes at once.
    public func sleep(for duration: Duration) -> Effect<Void, Never, NoRequirements> {
        Effect(core: raw.sleep(for: duration))
    }
}

extension TestClock: CoreClockConvertible {
    package var coreClock: CoreClock { raw }
}

extension TestClock {
    /// A layer that replaces the fiber's clock with a fresh test clock reading `initialTime`, as
    /// Effect's `TestClock.layer`; its ``liveClock`` is the clock it replaces.
    ///
    /// The layer also runs the fibers forked under it on a fresh ``TestExecutor`` unless they
    /// already run on one, so ``advance(by:)`` and ``setTime(to:)`` work under it outside
    /// ``runEffectTest(_:)`` too, waiting for those fibers to settle. Inside
    /// ``runEffectTest(_:)`` it only replaces the clock, such as to start at another time.
    public static func layer(
        initialTime: Instant = .epoch
    ) -> Layer<NoRequirements, Never, NoRequirements> {
        Layer(core: testClockLayer(initialTime: initialTime.raw))
    }

    /// An effect that moves the test runtime's clock forward by `duration`, waking every sleeper
    /// due by then in deadline order and letting the fibers settle after each.
    ///
    /// It dies with a defect naming the problem outside ``runEffectTest(_:)``, where the fiber's
    /// clock is not a test clock or its fibers do not run on a ``TestExecutor``.
    public static func advance(by duration: Duration) -> Effect<Void, Never, NoRequirements> {
        Effect(core: CoreEffectTesting.TestClock.advance(by: duration))
    }

    /// An effect that sets the test runtime's clock to `instant`, waking every sleeper due by
    /// then as ``advance(by:)`` does; setting an earlier time moves the clock back and wakes no
    /// one.
    public static func setTime(to instant: Instant) -> Effect<Void, Never, NoRequirements> {
        Effect(core: CoreEffectTesting.TestClock.setTime(to: instant.raw))
    }

    /// An effect that succeeds with the test runtime's ``TestClock``, and dies with a defect
    /// naming the problem outside a test runtime.
    public static var current: Effect<TestClock, Never, NoRequirements> {
        Effect<CoreEffectTesting.TestClock, Never, NoRequirements>(
            core: CoreEffectTesting.TestClock.current
        )
        .map(TestClock.init(raw:))
    }

    /// Runs `effect` on the test clock's ``liveClock``, so its sleeps and time reads use real
    /// time, as Effect's `TestClock.withLive`; dies with a defect outside a test runtime.
    public static func withLive<Success, Failure, Requirements>(
        _ effect: Effect<Success, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(core: CoreEffectTesting.TestClock.withLive(effect.eraseToCoreEffect()))
    }
}
