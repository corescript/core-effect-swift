---
id: guide.testing-effects
title: Testing Effects
---

# Testing Effects

## What it does

Effects that sleep, retry on a schedule, draw random numbers or log are hard to test against the real clock and the real generator: such tests are slow and flaky. `EffectTesting` replaces all of these with deterministic versions. Time moves only when the test moves it, and an hour of virtual time passes at once; random numbers follow a seed; log entries are kept for assertions. Before and between steps of virtual time, the test runtime lets every fiber run until it has nothing left to do but wait, so what a test observes after moving the clock never depends on thread timing.

The precise contracts are in the documentation comments of `TestClock`, `TestExecutor`, `TestRandom`, `TestLogger` and `runEffectTest` in [`Sources/EffectTesting`](../Sources/EffectTesting).

## How to use it

1. Add the `EffectTesting` product to the test target only, and `import EffectTesting` beside `import Effect` and `import Testing`.
2. Write each test as a Swift Testing `@Test` that runs the effect to check with `try await runEffectTest(effect)`. It runs the effect on a single-threaded `TestExecutor` with a fresh `TestClock`, `TestRandom` and `TestLogger`, returns the effect's value, and throws the effect's failure the way `Effect.run` does.
3. Start the work under test on a fiber with `forkChild()`, then move time with `TestClock.advance(by:)` or `TestClock.setTime(to:)`. Each sleeper due by then wakes in deadline order, and every fiber runs until it waits again before the next one wakes. The clock starts at the epoch.
4. Check what happened with `#yield` and `#expect`: read a `Ref`, join the fiber, or read the log entries kept so far with `#yield(TestLogger.capturedEntries)`.
5. Control randomness with `TestRandom.feedInts(_:)`, `feedDoubles(_:)` and `feedBooleans(_:)`, which queue the next draws; `TestRandom.layer(seed:)` starts a generator from another seed.

## Worked example

A retried effect backs off exponentially; the test observes each attempt at its virtual time:

```swift
import Effect
import EffectTesting
import Testing

struct TransientError: Error {}

@Test func retriesWithExponentialBackoff() async throws {
    try await runEffectTest(
        #effect(failing: TransientError.self) {
            let attempts = #yield(Ref.make(0))
            let fiber = #yield(
                #effect(failing: TransientError.self) {
                    let attempt = #yield(attempts.updateAndGet { $0 + 1 })
                    if attempt < 3 {
                        throw TransientError()
                    }
                    return "ok"
                }
                .retry(.exponential(base: .seconds(1)))
                .forkChild()
            )
            #yield(TestClock.advance(by: .seconds(1)))
            #expect(#yield(attempts.get) == 2)
            #yield(TestClock.advance(by: .seconds(2)))
            let value = #yield(fiber.join)
            #expect(value == "ok")
        }
    )
}
```

The first attempt fails at once and the retry sleeps one virtual second; after `advance(by: .seconds(1))` the second attempt has run and failed, and the retry sleeps two more. After `advance(by: .seconds(2))` the third attempt succeeds. The test takes milliseconds.

## Limits and edge cases

- Nothing moves time on its own. An effect that sleeps without a matching `advance` never wakes, so start such work on a fiber before moving the clock, as in the example.
- Fibers that wait on something outside the test runtime, such as a real network call inside `Effect.async`, count as waiting: moving the clock does not wait for them.
- `TestClock.advance(by:)` and `setTime(to:)` work only inside `runEffectTest` or under `TestClock.layer()`; elsewhere they die with a defect naming the problem.
- Each `runEffectTest` has its own clock, generator and logger, so tests never share state through them and can run in parallel.
