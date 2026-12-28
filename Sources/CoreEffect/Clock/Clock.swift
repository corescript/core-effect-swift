/// A source of time that effects read and sleep on, as Effect's `Clock` service.
///
/// The fiber's clock is the value of ``References/clock``: ``LiveClock`` by default, a test clock
/// under a test runtime. Every time operation of the runtime, ``Effect/sleep(for:)``, timeouts,
/// schedules and log timestamps, goes through it, so replacing it controls time everywhere.
public protocol Clock: Sendable {
    /// The current time, read without suspending.
    var now: Instant { get }

    /// An effect that suspends the fiber for `duration`, then succeeds with `()`.
    ///
    /// The sleep is interruptible, and interrupting it cancels its timer.
    func sleep(for duration: Duration) -> Effect
}

extension Clock {
    /// An effect that succeeds with the clock's current time as an ``Instant``.
    public var currentTime: Effect {
        .sync { self.now }
    }

    /// An effect that succeeds with the clock's current time in whole milliseconds since the Unix
    /// epoch, as an `Int`.
    public var currentTimeMilliseconds: Effect {
        .sync { self.now.millisecondsSinceEpoch }
    }
}

extension References {
    /// The clock effects read and sleep on; an `any` ``Clock``, by default ``LiveClock``.
    public static let clock = Reference("effect/Clock") { LiveClock() as any Clock }
}

extension FiberLoop {
    /// The fiber's clock.
    var clock: any Clock {
        context[References.clock] as? any Clock ?? LiveClock()
    }
}

extension Effect {
    /// An effect that succeeds with the fiber's ``Clock``.
    public static var clock: Effect {
        Effect(.withLoop { loop in .succeed(loop.clock) })
    }

    /// An effect that succeeds with the current time on the fiber's clock, as an ``Instant``.
    public static var currentTime: Effect {
        Effect(.withLoop { loop in .succeed(loop.clock.now) })
    }

    /// An effect that succeeds with the current time on the fiber's clock in whole milliseconds
    /// since the Unix epoch, as an `Int`.
    public static var currentTimeMilliseconds: Effect {
        Effect(.withLoop { loop in .succeed(loop.clock.now.millisecondsSinceEpoch) })
    }

    /// An effect that suspends the fiber for `duration` on its clock, then succeeds with `()`.
    ///
    /// The sleep is interruptible; interrupting it cancels the clock's timer.
    public static func sleep(for duration: Duration) -> Effect {
        Effect(.withLoop { loop in loop.clock.sleep(for: duration) })
    }
}
