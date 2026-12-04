public import CoreEffect
import Synchronization

/// A clock on virtual time, which moves only when a test moves it, as Effect's `TestClock`.
///
/// Sleeping on it registers a sleeper at a virtual deadline and suspends until the clock wakes
/// it. ``advance(by:)`` and ``setTime(to:)`` first let every fiber of the test runtime settle,
/// then wake the due sleepers one at a time in deadline order, ties in registration order,
/// letting the fibers settle again after each, so chained sleeps and schedules fire at their
/// exact virtual ticks; then they set the time and let the fibers settle once more. While a woken
/// fiber runs, the time reads as its sleeper's deadline. An interrupted sleep leaves the clock at
/// once, so it is never woken.
public final class TestClock: Clock {
    /// The clock ``withLive(_:)`` runs effects on.
    public let liveClock: any Clock
    private let state: Mutex<State>

    private struct State {
        var now: Instant
        var sleepers: [Sleeper] = []
        var nextSleeper = 0
    }

    private struct Sleeper {
        let deadline: Instant
        let id: Int
        let resume: @Sendable (Effect) -> Void
    }

    /// A clock reading `initialTime`, with no sleepers, whose ``withLive(_:)`` escapes to
    /// `liveClock`.
    public init(initialTime: Instant = .epoch, liveClock: any Clock = LiveClock()) {
        self.liveClock = liveClock
        state = Mutex(State(now: initialTime))
    }

    /// The clock's current virtual time.
    public var now: Instant {
        state.withLock { $0.now }
    }

    /// The deadlines of the fibers asleep on the clock, soonest first.
    public var pendingDeadlines: [Instant] {
        state.withLock { $0.sleepers.map(\.deadline) }
    }

    /// Suspends until the clock reaches its current time plus `duration`; a duration of zero or
    /// less completes at once.
    public func sleep(for duration: Duration) -> Effect {
        .suspend {
            guard duration > .zero else { return .void }
            return .callback { resume in
                let id = self.addSleeper(after: duration, resume)
                return .sync { self.removeSleeper(id) }
            }
        }
    }

    private func addSleeper(
        after duration: Duration,
        _ resume: @escaping @Sendable (Effect) -> Void
    )
        -> Int
    {
        state.withLock { state in
            let id = state.nextSleeper
            state.nextSleeper += 1
            let sleeper = Sleeper(
                deadline: state.now.advanced(by: duration),
                id: id,
                resume: resume
            )
            let index = state.sleepers.firstIndex { $0.deadline > sleeper.deadline }
            state.sleepers.insert(sleeper, at: index ?? state.sleepers.endIndex)
            return id
        }
    }

    private func removeSleeper(_ id: Int) {
        state.withLock { $0.sleepers.removeAll { $0.id == id } }
    }

    /// Removes the earliest sleeper due by `target` and moves the time to its deadline.
    private func popSleeper(dueBy target: Instant) -> Sleeper? {
        state.withLock { state in
            guard let first = state.sleepers.first, first.deadline <= target else { return nil }
            state.sleepers.removeFirst()
            state.now = max(state.now, first.deadline)
            return first
        }
    }

    private func setTime(_ target: Instant) {
        state.withLock { $0.now = target }
    }

    /// Wakes the sleepers due by `target` and sets the time to it, letting `executor` settle
    /// first, after each wake-up and at the end.
    func run(until target: @escaping @Sendable (Instant) -> Instant, on executor: TestExecutor)
        -> Effect
    {
        executor.drainUntilQuiescent()
            .flatMap { _ in
                let end = target(self.now)
                return self.wakeSleepers(dueBy: end, on: executor)
                    .flatMap { _ in
                        self.setTime(end)
                        return executor.drainUntilQuiescent()
                    }
            }
    }

    private func wakeSleepers(dueBy target: Instant, on executor: TestExecutor) -> Effect {
        .suspend {
            guard let sleeper = self.popSleeper(dueBy: target) else { return .void }
            sleeper.resume(.void)
            return executor.drainUntilQuiescent()
                .flatMap { _ in self.wakeSleepers(dueBy: target, on: executor) }
        }
    }
}

extension TestClock {
    /// An effect that moves the test runtime's clock forward by `duration`, waking every sleeper
    /// due by then in deadline order and letting the fibers settle after each.
    ///
    /// It dies with a ``TestRuntimeDefect`` outside a test runtime, where the fiber's clock is not
    /// a test clock or its scheduler is not a ``TestExecutor``.
    public static func advance(by duration: Duration) -> Effect {
        withTestRuntime { clock, executor in
            clock.run(until: { $0.advanced(by: duration) }, on: executor)
        }
    }

    /// An effect that sets the test runtime's clock to `instant`, waking every sleeper due by
    /// then as ``advance(by:)`` does.
    ///
    /// Setting an earlier time moves the clock back and wakes no one.
    public static func setTime(to instant: Instant) -> Effect {
        withTestRuntime { clock, executor in clock.run(until: { _ in instant }, on: executor) }
    }

    /// Runs `effect` on the test clock's ``liveClock``, so its sleeps and time reads use real
    /// time, as Effect's `TestClock.withLive`; dies with a ``TestRuntimeDefect`` outside a test
    /// runtime.
    public static func withLive(_ effect: Effect) -> Effect {
        current.flatMap { clock in
            effect.locally(References.clock, (clock as! TestClock).liveClock)
        }
    }

    /// An effect that succeeds with the test runtime's ``TestClock``, and dies with a
    /// ``TestRuntimeDefect`` outside a test runtime.
    public static var current: Effect {
        Effect.clock.flatMap { clock in
            guard let clock = clock as? TestClock else {
                return .die(TestRuntimeDefect.notATestClock(clock))
            }
            return .succeed(clock)
        }
    }

    private static func withTestRuntime(
        _ body: @escaping @Sendable (TestClock, TestExecutor) -> Effect
    ) -> Effect {
        current.flatMap { clock in
            let clock = clock as! TestClock
            return Effect.reference(References.scheduler).flatMap { scheduler in
                guard let executor = (scheduler as? Scheduler)?.executor as? TestExecutor else {
                    return .die(TestRuntimeDefect.notATestExecutor)
                }
                return body(clock, executor)
            }
        }
    }
}

/// The defect of a test-runtime operation run outside a test runtime.
public enum TestRuntimeDefect: Error, Sendable, Equatable, CustomStringConvertible {
    /// The fiber's clock, named here, is not a ``TestClock``.
    case notATestClock(String)
    /// The fiber's scheduler does not run on a ``TestExecutor``.
    case notATestExecutor
    /// The fiber's ``References/random`` is not a ``TestRandom``.
    case notATestRandom
    /// The fiber's ``References/logger`` is not a ``TestLogger``.
    case notATestLogger

    static func notATestClock(_ clock: Any) -> TestRuntimeDefect {
        .notATestClock(String(describing: type(of: clock)))
    }

    /// A sentence naming what is missing and how to get it.
    public var description: String {
        let advice = "Run the effect with runTest(_:) or on a TestRuntime."
        return switch self {
        case .notATestClock(let clock):
            "The test clock was used outside a test runtime: the fiber's clock is \(clock). "
                + advice
        case .notATestExecutor:
            "The test clock was moved outside a test runtime: the fiber does not run on a "
                + "TestExecutor, so the clock cannot wait for fibers to settle. " + advice
        case .notATestRandom:
            "TestRandom was used outside a test runtime: the fiber's random is not a TestRandom. "
                + advice
        case .notATestLogger:
            "TestLogger was used outside a test runtime: the fiber's logger is not a TestLogger. "
                + advice
        }
    }
}
