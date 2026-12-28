import Effect
import EffectTesting
import Testing

// The worked example of `guides/testing-effects.md` and CS-0001's testing section, verbatim.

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
