import CoreEffect
import CoreEffectTesting
import Testing

@Suite("TestRandom")
struct TestRandomTests {
    @Test("fed values come out first, in order, then seeded draws")
    func fedValuesComeFirst() async throws {
        let program = TestRandom.feedInts([7, 8])
            .andThen(TestRandom.feedDoubles([0.25]))
            .andThen(TestRandom.feedBooleans([false, true]))
            .andThen(
                .all([
                    .randomInt, .randomInt, .randomDouble, .randomBool, .randomBool, .randomInt,
                ])
            )
        let values = try await testValue(program, as: [Any].self)
        #expect(values[0] as? Int == 7)
        #expect(values[1] as? Int == 8)
        #expect(values[2] as? Double == 0.25)
        #expect(values[3] as? Bool == false)
        #expect(values[4] as? Bool == true)
        #expect(values[5] as? Int == SeededRandom(seed: 0).nextInt())
    }

    @Test("the same seed draws the same sequence")
    func seededDeterminism() async throws {
        let draws = Effect.all([.randomDouble, .randomDouble, .randomDouble])
        let first = try await testValue(draws, as: [Any].self).compactMap { $0 as? Double }
        let second = try await testValue(draws, as: [Any].self).compactMap { $0 as? Double }
        #expect(first == second)
        #expect(first.count == 3)
    }

    @Test("feeding outside a test runtime dies naming the problem")
    func feedOutsideTestRuntime() async {
        let exit = await Effect.runExit(TestRandom.feedInts([1]))
        #expect(exit.cause?.firstDefect as? TestRuntimeDefect == .notATestRandom)
    }
}
