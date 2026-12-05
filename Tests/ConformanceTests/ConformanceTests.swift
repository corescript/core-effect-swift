import CoreEffect
import CoreEffectTesting
import Testing

/// The cross-runtime conformance suite of `corescript/core-effect-conformance`, run against
/// `CoreEffect` for every scenario whose capabilities this adapter claims, each on a fresh test
/// runtime whose clock starts at 0, as the suite requires.
@Suite("Conformance")
struct ConformanceTests {
    @Test("Every vendored scenario loads, and this adapter claims what each one needs")
    func fixturesLoad() {
        #expect(ScenarioFixtures.all.count == 65)
        #expect(ScenarioFixtures.runnable.count == ScenarioFixtures.all.count)
    }

    @Test(.timeLimit(.minutes(1)), arguments: ScenarioFixtures.runnable)
    func scenario(_ scenario: Scenario) async throws {
        let run = ScenarioRun(scenario)
        let program = try Environment(run: run).interpret(scenario.program)
        let exit = await TestRuntime().runExit(program)
        let outcome = try Normalization.outcome(exit, expected: scenario.expected.exit)
        #expect(outcome == scenario.expected.exit)
        #expect(run.recordedEvents == scenario.expected.events)
    }
}
