import Effect
import EffectTesting
import Synchronization
import Testing

/// The typed side of Effect 4.1.7 `packages/effect/test/Tracer.test.ts`: spans read back as
/// typed `Span` values, a typed failure leaving a span reports it, and typed tracers are told
/// of every span.
@Suite("Tracer")
struct TracerTests {
    @Test("Effect.withSpan - should capture only the span frame for a string failure")
    func failureCarriesSpanFrame() async {
        let exit = await Effect.runExit(
            Effect<Int, TestError, NoRequirements>.fail(TestError("boom")).withSpan("test")
        )
        let cause = exit.cause
        #expect(cause?.firstError == TestError("boom"))
        #expect(
            cause?.formattedDescription().contains("at test (EffectTests/TracerTests.swift:")
                == true
        )
    }

    @Test("Effect.withSpan - should set the parent span")
    func parentSpan() async throws {
        let span = try #require(
            try await Effect.run(Effect.currentSpan.withSpan("A").withSpan("B"))
        )
        #expect(span.name == "A")
        #expect(span.parent?.name == "B")
        #expect(span.traceID == span.parent?.traceID)
        #expect(span.location?.fileID == "EffectTests/TracerTests.swift")
    }

    @Test("Effect.withSpan - should not set the parent span when none exists")
    func noParentSpan() async throws {
        let span = try #require(try await Effect.run(Effect.currentSpan.withSpan("A")))
        #expect(span.parent == nil)
        #expect(try await Effect.run(Effect.currentSpan) == nil)
    }

    @Test("Effect.withSpan - should set the correct start and end time")
    func startAndEndTime() async throws {
        let span = try #require(
            try await runEffectTest(
                Effect.sleep(for: .seconds(1)).andThen(Effect.currentSpan).withSpan("A")
                    .forkChild()
                    .flatMap { fiber in TestClock.advance(by: .seconds(2)).andThen(fiber.join) }
            )
        )
        #expect(span.startTime == .epoch)
        #expect(span.endTime == Instant(millisecondsSinceEpoch: 1000))
        #expect(span.exit?.isSuccess == true)
    }

    @Test("Effect.annotateSpans - should allow adding span attributes as key/value pairs")
    func annotateCurrentSpan() async throws {
        let span = try #require(
            try await Effect.run(
                Effect.annotateCurrentSpan("user", "u1").andThen(Effect.currentSpan)
                    .withSpan("A", attributes: ["code.lineno": 1])
            )
        )
        #expect(span.attributes["user"] as? String == "u1")
        #expect(span.attributes["code.lineno"] as? Int == 1)
    }

    @Test("a typed tracer provided as References.Tracer is told of each span")
    func typedTracer() async throws {
        let tracer = RecordingTracer()
        try await Effect.run(
            Effect.void.withSpan("inner").withSpan("outer")
                .providingReference(References.Tracer.self, tracer)
        )
        #expect(tracer.events == ["start outer", "start inner", "end inner", "end outer"])
        #expect(References.Tracer.defaultValue is NativeTracer)
    }
}

/// A tracer that records when each span starts and ends.
private final class RecordingTracer: Tracer {
    private let recorded = Mutex<[String]>([])

    var events: [String] { recorded.withLock { $0 } }

    func spanStarted(_ span: Span) {
        recorded.withLock { $0.append("start \(span.name)") }
    }

    func spanEnded(_ span: Span) {
        recorded.withLock { $0.append("end \(span.name)") }
    }
}
