import CoreEffect
import CoreEffectTesting
import Testing

@Suite("TestLogger")
struct TestLoggerTests {
    @Test("captures level, message, annotations, spans and cause")
    func capturesStructuredEntries() async throws {
        let failure = Cause.failure("boom")
        let program = Effect.logError("failed", failure)
            .annotateLogs("request", "42")
            .withLogSpan("checkout")
            .andThen(Effect.logDebug("details"))
            .andThen(TestLogger.capturedEntries)
        let entries = try await testValue(program, as: [LogEntry].self)
        #expect(entries.count == 2)
        #expect(entries[0].level == .error)
        #expect(entries[0].message == "failed")
        #expect(entries[0].cause.firstError as? String == "boom")
        #expect(entries[0].annotations["request"] as? String == "42")
        #expect(entries[0].spans.map(\.label) == ["checkout"])
        #expect(entries[1].level == .debug)
        #expect(entries[1].annotations.isEmpty)
    }

    @Test("reading the captured entries outside a test runtime dies naming the problem")
    func outsideTestRuntime() async {
        let exit = await Effect.runExit(TestLogger.capturedEntries)
        #expect(exit.cause?.firstDefect as? TestRuntimeDefect == .notATestLogger)
    }
}
