import Effect
import Testing

/// The typed counterparts of Effect 4.1.7 `Ref.test.ts` and `Deferred.test.ts` (CS-0001 §9 and
/// §10).
@Suite("Ref and Deferred")
struct PrimitivesTests {
    private enum State: Sendable, Equatable {
        case active, changed, closed
    }

    @Test("get returns the current value")
    func refGet() async throws {
        #expect(try await Effect.run(Ref("value").get) == "value")
        #expect(try await Effect.run(Ref.make(3).flatMap(\.get)) == 3)
    }

    @Test("getAndSet returns the previous value and stores the replacement")
    func refGetAndSet() async throws {
        let ref = Ref(State.active)
        #expect(try await Effect.run(ref.getAndSet(.changed)) == .active)
        #expect(ref.getSync() == .changed)
    }

    @Test("getAndUpdate returns the previous value and stores the computed value")
    func refGetAndUpdate() async throws {
        let ref = Ref(1)
        #expect(try await Effect.run(ref.getAndUpdate { $0 + 1 }) == 1)
        #expect(ref.getSync() == 2)
    }

    @Test("set, update and updateAndGet store the value")
    func refSetAndUpdate() async throws {
        let ref = Ref(1)
        try await Effect.run(ref.set(5))
        try await Effect.run(ref.update { $0 * 2 })
        #expect(try await Effect.run(ref.updateAndGet { $0 + 1 }) == 11)
        ref.setSync(0)
        #expect(ref.getSync() == 0)
    }

    @Test("updateSome applies matching transitions to the stored state")
    func refUpdateSome() async throws {
        let ref = Ref(State.active)
        try await Effect.run(ref.updateSome { $0 == .closed ? .active : nil })
        #expect(ref.getSync() == .active)
        try await Effect.run(ref.updateSome { $0 == .active ? .changed : nil })
        #expect(ref.getSync() == .changed)
    }

    @Test("modify returns a result while storing the new value")
    func refModify() async throws {
        let ref = Ref(State.active)
        #expect(try await Effect.run(ref.modify { _ in ("hello", .changed) }) == "hello")
        #expect(ref.getSync() == .changed)
    }

    @Test("modifySome returns a result while applying matching transitions")
    func refModifySome() async throws {
        let ref = Ref(State.active)
        #expect(try await Effect.run(ref.modifySome { _ in ("kept", nil) }) == "kept")
        #expect(ref.getSync() == .active)
        #expect(try await Effect.run(ref.modifySome { _ in ("changed", .closed) }) == "changed")
        #expect(ref.getSync() == .closed)
    }

    @Test("succeed - should propagate the value")
    func deferredSucceed() async throws {
        let deferred = Deferred<Int, TestError>()
        #expect(try await Effect.run(deferred.succeed(32)))
        #expect(try await Effect.run(deferred.awaitValue) == 32)
        #expect(try await Effect.run(deferred.succeed(1)) == false)
    }

    @Test("complete - should memoize the result of the provided effect")
    func deferredCompleteMemoizes() async throws {
        let deferred = Deferred<Int, Never>()
        let counter = Ref(0)
        let first = try await Effect.run(
            deferred.complete(running: counter.updateAndGet { $0 + 1 })
        )
        let second = try await Effect.run(
            deferred.complete(running: counter.updateAndGet { $0 + 1 })
        )
        #expect(first && !second)
        #expect(try await Effect.run(deferred.awaitValue) == 1)
        #expect(try await Effect.run(deferred.awaitValue) == 1)
    }

    @Test("completeWith - should not memoize the provided effect")
    func deferredCompleteWith() async throws {
        let deferred = Deferred<Int, Never>()
        let counter = Ref(0)
        #expect(try await Effect.run(deferred.completeWith(counter.updateAndGet { $0 + 1 })))
        #expect(try await Effect.run(deferred.awaitValue) == 1)
        #expect(try await Effect.run(deferred.awaitValue) == 2)
    }

    @Test("fail - should propagate the failure")
    func deferredFail() async throws {
        let deferred = Deferred<Int, TestError>()
        #expect(try await Effect.run(deferred.fail(TestError("e"))))
        #expect(await Effect.runExit(deferred.awaitValue).cause?.firstError == TestError("e"))
    }

    @Test("interrupt - should propagate the interruption")
    func deferredInterrupt() async throws {
        let deferred = Deferred<Int, TestError>()
        #expect(try await Effect.run(deferred.interrupt))
        #expect(await Effect.runExit(deferred.awaitValue).cause?.hasInterruptsOnly == true)
    }

    @Test("await - interrupting a suspended waiter removes it")
    func deferredInterruptedWaiter() async throws {
        let deferred = Deferred<Int, Never>()
        let waiter = Effect.fork(deferred.awaitValue)
        let exit = try await Effect.run(waiter.interrupt)
        #expect(exit.cause?.hasInterruptsOnly == true)
        #expect(try await Effect.run(deferred.succeed(1)))
    }

    @Test("poll - should return Option.none when the deferred is incomplete")
    func deferredPollIncomplete() async throws {
        let deferred = Deferred<Int, TestError>()
        #expect(try await Effect.run(deferred.poll) == nil)
        #expect(try await Effect.run(deferred.isDone) == false)
    }

    @Test("poll - should return Option.some when the deferred was completed, failed or interrupted")
    func deferredPollCompleted() async throws {
        let succeeded = Deferred<Int, TestError>()
        _ = succeeded.completeSync(with: .succeed(1))
        #expect(try await Effect.run(succeeded.poll)?.shape == "Success(1)")
        let failed = Deferred<Int, TestError>()
        _ = try await Effect.run(failed.fail(TestError("e")))
        #expect(try await Effect.run(failed.poll)?.shape == "Failure(Fail(TestError(e)))")
        let interrupted = Deferred<Int, TestError>()
        _ = try await Effect.run(interrupted.interrupt(as: 1))
        #expect(try await Effect.run(interrupted.poll)?.cause?.interruptors == [1])
        #expect(try await Effect.run(interrupted.isDone))
    }

    @Test("isDone - should return true when failed or died")
    func deferredIsDone() async throws {
        let deferred = Deferred<Int, TestError>()
        _ = try await Effect.run(deferred.die(TestError("d")))
        #expect(try await Effect.run(deferred.isDone))
        let cause = Deferred<Int, TestError>()
        _ = try await Effect.run(cause.failCause(.interruption(fiberID: 2)))
        #expect(await Effect.runExit(cause.awaitValue).cause?.interruptors == [2])
    }
}
