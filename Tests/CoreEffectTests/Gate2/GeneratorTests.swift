import CoreEffect
import Testing

/// CS-0001 verification gate 2: hand-written `Generator` state machines, shaped as CoreScript
/// compiles TypeScript generator functions, driven by `Effect.gen`.
@Suite("Generator")
struct GeneratorTests {
    @Test("next resumes the generator with the value of each yielded effect")
    func nextResumesWithValues() async throws {
        let sum = Effect.gen { Summing(Effect.succeed(1), .succeed(2), .yieldNow.as(3)) }
        #expect(try await value(sum, as: Int.self) == 6)
        #expect(try Effect.runSync(Effect.gen { Summing(.succeed(4), .succeed(5)) }) as? Int == 9)
    }

    @Test("gen creates a new generator each time the effect runs")
    func freshGeneratorPerRun() async throws {
        let created = Ref(0)
        let effect = Effect.gen {
            created.setSync((created.getSync() as! Int) + 1)
            return Summing(.succeed(1))
        }
        #expect(try await value(effect.andThen(effect), as: Int.self) == 1)
        #expect(created.getSync() as? Int == 2)
    }

    @Test(
        "a failing yielded effect unwinds finally blocks through return before the cause propagates"
    )
    func failureUnwindsFinally() async {
        let log = Log()
        let exit = await runExit(
            Effect.gen { TryFinally(body: .fail("boom"), finally: log.record("finally"), log: log) }
                .onExit { _ in log.record("after unwinding") }
        )
        #expect(exit.shape == #"Failure(Fail("boom"))"#)
        #expect(log.entries == ["try", "return", "finally", "finally done", "after unwinding"])
    }

    @Test("a yield inside finally runs before the unwinding continues, even when it suspends")
    func suspendingFinally() async {
        let log = Log()
        let finally = Effect.yieldNow.andThen(log.record("finally"))
        let exit = await runExit(
            Effect.gen { TryFinally(body: .die("bug"), finally: finally, log: log) }
        )
        #expect(exit.shape == #"Failure(Die("bug"))"#)
        #expect(log.entries == ["try", "return", "finally", "finally done"])
    }

    @Test("interruption unwinds finally blocks uninterruptibly before the fiber exits")
    func interruptionUnwindsFinally() async throws {
        let log = Log()
        let started = Deferred()
        let release = Deferred()
        let fiber = try await forkImmediately(
            .gen {
                TryFinally(
                    body: started.succeed(()).andThen(.never),
                    finally: release.awaitValue.andThen(log.record("finally")),
                    log: log
                )
            }
        )
        _ = try await run(started.awaitValue)
        fiber.interruptSync(as: 9)
        #expect(fiber.poll() == nil)
        release.open()
        let exit = await fiber.awaitExit()
        #expect(exit.cause?.interruptors == [9])
        #expect(log.entries == ["try", "return", "finally", "finally done"])
    }

    @Test("a failure inside finally joins the cause that unwound the generator")
    func failingFinally() async {
        let log = Log()
        let exit = await runExit(
            Effect.gen { TryFinally(body: .fail("boom"), finally: .die("cleanup"), log: log) }
        )
        #expect(exit.shape == #"Failure(Die("boom"), Die("cleanup"))"#)
        #expect(log.entries == ["try", "return"])
    }

    @Test("an error the generator throws is a defect and needs no unwinding")
    func thrownErrorIsDefect() async {
        let log = Log()
        let exit = await runExit(Effect.gen { Throwing(log: log) })
        #expect(exit.shape == "Failure(Die(TestError(thrown from the body)))")
        #expect(log.entries == ["before throw"])
    }

    @Test("throw resumes a delegated generator at its pending yield, where it catches the error")
    func throwIntoDelegatedGenerator() async throws {
        let effect = Effect.gen { Delegating() }
        #expect(try await value(effect, as: [Int].self) == [10, 11, -1])
    }

    @Test("a plain generator iterates as a Swift sequence, and return runs its finally block")
    func plainGeneratorProtocol() throws {
        #expect(Array(Counter(limit: 3)) == [0, 1, 2, -1])
        var counter = Counter(limit: 10)
        #expect(counter.next() == 0)
        guard case .yielded(let cleanup) = try counter.return("stopped") else {
            Issue.record("expected the finally block to yield")
            return
        }
        #expect(cleanup == -1)
        guard case .returned(let result) = try counter.next(nil) else {
            Issue.record("expected the generator to return")
            return
        }
        #expect(result == "stopped")
        #expect(counter.next() == nil)
    }
}

/// `function* () { let sum = 0; for (const e of effects) sum += yield* e; return sum }`.
private final class Summing: Generator {
    private let effects: [Effect]
    private var index = 0
    private var sum = 0

    init(_ effects: Effect...) {
        self.effects = effects
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        if index > 0 { sum += try Box(value).unbox(as: Int.self) }
        guard index < effects.count else { return .returned(sum) }
        defer { index += 1 }
        return .yielded(effects[index])
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        index = effects.count
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        index = effects.count
        return .returned(value)
    }
}

/// `function* () { try { log("try"); yield* body } finally { yield* finally; log("finally done") } }`.
private final class TryFinally: Generator {
    private enum State { case start, inBody, inFinally, done }

    private let body: Effect
    private let finally: Effect
    private let log: Log
    private var state = State.start
    private var returning: Any = ()

    init(body: Effect, finally: Effect, log: Log) {
        self.body = body
        self.finally = finally
        self.log = log
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        switch state {
        case .start:
            log.append("try")
            state = .inBody
            return .yielded(body)
        case .inBody:
            state = .inFinally
            return .yielded(finally)
        case .inFinally:
            log.append("finally done")
            state = .done
            return .returned(returning)
        case .done:
            return .returned(returning)
        }
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        state = .done
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        guard state == .inBody else {
            state = .done
            return .returned(value)
        }
        log.append("return")
        returning = value
        state = .inFinally
        return .yielded(finally)
    }
}

/// `function* () { log("before throw"); throw new Error(...) }`.
private final class Throwing: Generator {
    private let log: Log

    init(log: Log) {
        self.log = log
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        log.append("before throw")
        throw TestError("thrown from the body")
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        .returned(value)
    }
}

/// An effect generator that drives a plain generator by hand:
/// `const c = counter(); const a = c.next(); const b = c.next(); c.throw(stop); return [a, b, c.next()]`,
/// where each value also passes through a yielded effect.
private final class Delegating: Generator {
    private var counter = Counter(limit: 100, start: 10)
    private var collected: [Int] = []

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        if let value = value as? Int { collected.append(value) }
        switch collected.count {
        case 0, 1:
            guard case .yielded(let item) = try counter.next(nil) else {
                return .returned(collected)
            }
            return .yielded(.succeed(item))
        case 2:
            guard case .yielded(let item) = try counter.throw(TestError("stop")) else {
                return .returned(collected)
            }
            return .yielded(.succeed(item))
        default:
            return .returned(collected)
        }
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        throw TestError("\(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        .returned(value)
    }
}

/// `function* (limit) { let i = start; try { while (i < limit) { try { yield i++ } catch { break } } }
/// finally { yield -1 } return "done" }`: a caught `throw` ends the loop, and the `finally` block
/// yields `-1` before the generator returns.
private struct Counter: Generator {
    private enum State { case looping, inFinally, done }

    private let limit: Int
    private var current: Int
    private var state = State.looping
    private var result = "done"

    init(limit: Int, start: Int = 0) {
        self.limit = limit
        current = start
    }

    mutating func next(_ value: Int?) throws -> GeneratorResult<Int, String> {
        switch state {
        case .looping:
            guard current < limit else { return enterFinally() }
            defer { current += 1 }
            return .yielded(current)
        case .inFinally:
            state = .done
            return .returned(result)
        case .done:
            return .returned(result)
        }
    }

    mutating func `throw`(_ error: Any) throws -> GeneratorResult<Int, String> {
        guard state == .looping else {
            state = .done
            throw TestError("\(error)")
        }
        return enterFinally()
    }

    mutating func `return`(_ value: String) throws -> GeneratorResult<Int, String> {
        guard state == .looping else {
            state = .done
            return .returned(value)
        }
        result = value
        return enterFinally()
    }

    private mutating func enterFinally() -> GeneratorResult<Int, String> {
        state = .inFinally
        return .yielded(-1)
    }
}
