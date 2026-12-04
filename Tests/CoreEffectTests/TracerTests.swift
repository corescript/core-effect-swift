import CoreEffect
import CoreEffectTesting
import Synchronization
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Tracer.test.ts`.
@Suite("Tracer")
struct TracerTests {
    private static func span(_ effect: Effect) async throws -> Span {
        try await value(effect.map { $0 as! Span? as Any }, as: Span?.self)!
    }

    @Test("Effect.withSpan - should capture only the span frame for a string failure")
    func failureCarriesSpanFrame() async {
        let exit = await runExit(Effect.fail("boom").withSpan("test"))
        let cause = exit.cause!
        let span = cause.annotations[Span.causeAnnotationKey] as? Span
        #expect(span?.name == "test")
        #expect(span?.location?.fileID == "CoreEffectTests/TracerTests.swift")
        let report = cause.formattedDescription()
        #expect(report.contains(#"Failure: "boom""#))
        #expect(report.contains("at test (CoreEffectTests/TracerTests.swift:"))
    }

    @Test("Effect.withSpan - the innermost span a failure crosses is the one recorded")
    func innermostSpanWins() async {
        let exit = await runExit(Effect.die("bug").withSpan("inner").withSpan("outer"))
        let span = exit.cause?.annotations[Span.causeAnnotationKey] as? Span
        #expect(span?.name == "inner")
        #expect(span?.description.hasPrefix("at inner (") == true)
        #expect(span?.description.contains(", at outer (") == true)
    }

    @Test("Effect.withSpan - should set the parent span")
    func setsParentSpan() async throws {
        let span = try await Self.span(Effect.currentSpan.withSpan("A").withSpan("B"))
        #expect(span.name == "A")
        #expect(span.parent?.name == "B")
        #expect(span.traceID == span.parent?.traceID)
        #expect(span.spanID != span.parent?.spanID)
    }

    @Test("Effect.withSpan - should not set the parent span when none exists")
    func noParentSpan() async throws {
        let span = try await Self.span(Effect.currentSpan.withSpan("A"))
        #expect(span.name == "A")
        #expect(span.parent == nil)
        #expect(span.spanID.count == 16)
        #expect(span.traceID.count == 32)
    }

    @Test("Effect.withSpan - should set the correct start and end time")
    func startAndEndTime() async throws {
        let program = Effect.sleep(for: .seconds(1)).andThen(.currentSpan).withSpan("A")
            .forkChild()
            .flatMap(as: Fiber.self) { fiber in
                TestClock.advance(by: .seconds(2)).andThen(fiber.join)
            }
        let span = try Box(try await runTest(program)).unbox(as: Span?.self)!
        #expect(span.name == "A")
        #expect(span.startTime == .epoch)
        #expect(span.endTime == Instant(millisecondsSinceEpoch: 1000))
        #expect(span.exit?.isSuccess == true)
    }

    @Test("Effect.withSpan - should attach attributes and kind to the current span")
    func attachesAttributes() async throws {
        let span = try await Self.span(
            Effect.currentSpan.withSpan("test-span", attributes: ["code.lineno": 1])
        )
        #expect(span.attributes["code.lineno"] as? Int == 1)
    }

    @Test("ended spans - ignores mutations after end")
    func ignoresMutationsAfterEnd() {
        let span = Span(name: "A", parent: nil, startTime: .epoch)
        #expect(span.end(at: Instant(millisecondsSinceEpoch: 1), exit: .void))
        span.setAttribute("late", true)
        #expect(!span.end(at: Instant(millisecondsSinceEpoch: 3), exit: .fail("late")))
        #expect(span.endTime == Instant(millisecondsSinceEpoch: 1))
        #expect(span.exit?.isSuccess == true)
        #expect(span.attributes["late"] == nil)
    }

    @Test("Effect.annotateCurrentSpan - should allow adding attributes to the current span")
    func annotateCurrentSpan() async throws {
        let span = try await Self.span(
            Effect.annotateCurrentSpan("key", "value").andThen(.currentSpan).withSpan("A")
        )
        #expect(span.attributes["key"] as? String == "value")
    }

    @Test("ends interrupted spans and restores the parent for outer finalizers")
    func interruptedSpansEnd() async throws {
        let tracer = RecordingTracer()
        let seen = Mutex<String?>(nil)
        let finalizer = Effect.currentSpan.map { span in
            seen.withLock { $0 = (span as? Span)?.name }
        }
        let traced = Effect.never.withSpan("inner").ensuring(finalizer).withSpan("outer")
        let program = traced.forkChild()
            .flatMap(as: Fiber.self) { fiber in Effect.yieldNow.andThen(fiber.interrupt) }
            .locally(References.tracer, tracer as any Tracer)
        _ = try await runTest(program)
        #expect(tracer.started == ["outer", "inner"])
        #expect(tracer.ended == ["inner", "outer"])
        #expect(seen.withLock { $0 } == "outer")
    }

    @Test("the tracer reference defaults to the native tracer")
    func defaultTracer() async throws {
        #expect(
            try await value(.reference(References.tracer), as: (any Tracer).self) is NativeTracer
        )
    }
}

/// A tracer that records the names of the spans it is told about.
private final class RecordingTracer: Tracer {
    private let events = Mutex<(started: [String], ended: [String])>(([], []))

    func spanStarted(_ span: Span) {
        events.withLock { $0.started.append(span.name) }
    }

    func spanEnded(_ span: Span) {
        events.withLock { $0.ended.append(span.name) }
    }

    var started: [String] { events.withLock { $0.started } }
    var ended: [String] { events.withLock { $0.ended } }
}
