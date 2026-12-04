import Effect
import EffectTesting
import Testing

// The test runtime, used as a dependent package's tests use it: through `import Effect` and
// `import EffectTesting` alone.
@Suite("EffectTesting as a dependency")
struct EffectTestingTests {
    @Test("Virtual time wakes a sleeping fiber at once, and random draws follow what was fed")
    func virtualTimeAndFedRandom() async throws {
        let (woke, draw) = try await runEffectTest(
            Effect.sleep(for: .seconds(3600)).as("woke").forkChild()
                .flatMap { fiber in
                    TestClock.advance(by: .seconds(3600))
                        .andThen(TestRandom.feedInts([7]))
                        .andThen(Effect.all(fiber.join, .randomInt))
                }
        )
        #expect(woke == "woke")
        #expect(draw == 7)
    }

    @Test("A test clock layer starts the clock where the test needs it")
    func testClockLayer() async throws {
        let now = try await runEffectTest(
            Effect.currentTimeMilliseconds
                .providing(TestClock.layer(initialTime: Instant(millisecondsSinceEpoch: 5000)))
        )
        #expect(now == 5000)
    }
}
