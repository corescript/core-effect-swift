import CoreEffect
import CoreEffectTesting

// The erased layers behind `TestClock.layer(initialTime:)` and `TestRandom.layer(seed:)`. This
// file imports only the erased modules; the erased test types are qualified because this
// module's typed ones of the same names shadow them.

/// A layer that provides a fresh test clock reading `initialTime` as the fiber's clock, and a
/// fresh test executor as its scheduler unless the fiber already runs on one, so that the clock
/// can wait for the fibers forked under the layer to settle.
///
/// The test clock's live clock is the clock it replaces, or that clock's own live clock when it
/// is a test clock too.
func testClockLayer(initialTime: CoreEffect.Instant) -> CoreEffect.Layer {
    .memoized { _, _ in
        CoreEffect.Effect.clock.flatMap { current in
            let current = try Box(current).unbox(as: (any CoreEffect.Clock).self)
            return CoreEffect.Effect.reference(CoreEffect.References.scheduler)
                .map { scheduler in
                    testClockContext(
                        initialTime: initialTime,
                        replacing: current,
                        scheduler: scheduler as? CoreEffect.Scheduler
                    )
                }
        }
    }
}

private func testClockContext(
    initialTime: CoreEffect.Instant,
    replacing current: any CoreEffect.Clock,
    scheduler: CoreEffect.Scheduler?
) -> CoreEffect.Context {
    let clock = CoreEffectTesting.TestClock(
        initialTime: initialTime,
        liveClock: (current as? CoreEffectTesting.TestClock)?.liveClock ?? current
    )
    let context = CoreEffect.Context()
        .adding(CoreEffect.References.clock, clock as any CoreEffect.Clock)
    guard !(scheduler?.executor is CoreEffectTesting.TestExecutor) else { return context }
    return context.adding(
        CoreEffect.References.scheduler,
        CoreEffect.Scheduler(executor: CoreEffectTesting.TestExecutor())
    )
}

/// A layer that provides a fresh test generator seeded with `seed` as the fiber's generator.
func testRandomLayer(seed: UInt64) -> CoreEffect.Layer {
    .sync(CoreEffect.References.random.id) {
        CoreEffectTesting.TestRandom(seed: seed) as any CoreEffect.Random
    }
}
