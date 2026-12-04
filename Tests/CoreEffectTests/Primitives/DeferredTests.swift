import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Deferred.test.ts`.
@Suite("Deferred")
struct DeferredTests {
    @Test("succeed - should propagate the value")
    func succeed() async throws {
        let deferred = Deferred()
        #expect(try await value(deferred.succeed(1), as: Bool.self))
        #expect(try await value(deferred.awaitValue, as: Int.self) == 1)
    }

    @Test("complete - should memoize the result of the provided effect")
    func completeMemoizes() async throws {
        let deferred = Deferred()
        let counter = Ref(0)
        _ = try await run(deferred.complete(running: counter.updateAndGet { ($0 as! Int) + 1 }))
        #expect(try await value(deferred.awaitValue, as: Int.self) == 1)
        #expect(try await value(deferred.awaitValue, as: Int.self) == 1)
    }

    @Test("completeWith - should not memoize the provided effect")
    func completeWithDoesNotMemoize() async throws {
        let deferred = Deferred()
        let counter = Ref(0)
        _ = try await run(deferred.completeWith(counter.updateAndGet { ($0 as! Int) + 1 }))
        #expect(try await value(deferred.awaitValue, as: Int.self) == 1)
        #expect(try await value(deferred.awaitValue, as: Int.self) == 2)
    }

    @Test("fail - should propagate the failure")
    func fail() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.fail("error"))
        #expect(await runExit(deferred.awaitValue).shape == #"Failure(Fail("error"))"#)
    }

    @Test("complete - should memoize the failure of the provided effect")
    func completeMemoizesFailure() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.complete(running: .fail("error")))
        #expect(await runExit(deferred.awaitValue).shape == #"Failure(Fail("error"))"#)
        #expect(await runExit(deferred.awaitValue).shape == #"Failure(Fail("error"))"#)
    }

    @Test("completeWith - should memoize the provided effect")
    func completeWithFailure() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.completeWith(.fail("error")))
        #expect(await runExit(deferred.awaitValue).shape == #"Failure(Fail("error"))"#)
        #expect(await runExit(deferred.awaitValue).shape == #"Failure(Fail("error"))"#)
    }

    @Test("interrupt - should propagate the interruption")
    func interrupt() async throws {
        let deferred = Deferred()
        #expect(try await value(deferred.interrupt, as: Bool.self))
        #expect(await runExit(deferred.awaitValue).cause?.hasInterruptsOnly == true)
    }

    @Test("await - interrupting a suspended waiter removes it")
    func interruptedWaiterIsRemoved() async throws {
        let deferred = Deferred()
        let interrupted = try await forkImmediately(deferred.awaitValue)
        let live = try await forkImmediately(deferred.awaitValue)
        _ = try await run(interrupted.interrupt)
        #expect(await interrupted.awaitExit().hasInterrupts)
        _ = try await run(deferred.succeed(1))
        #expect(await live.awaitExit().shape == "Success(1)")
    }

    @Test("done with an interrupt cause resumes every suspended waiter")
    func interruptResumesEveryWaiter() async throws {
        let deferred = Deferred()
        let first = try await forkImmediately(deferred.awaitValue)
        let second = try await forkImmediately(deferred.awaitValue)
        _ = try await run(deferred.interrupt(as: 7))
        #expect(await first.awaitExit().cause?.interruptors == [7])
        #expect(await second.awaitExit().cause?.interruptors == [7])
    }

    @Test("poll - should return Option.none when the deferred is incomplete")
    func pollIncomplete() async throws {
        #expect(try await value(Deferred().poll, as: Effect?.self) == nil)
    }

    @Test("poll - should return Option.some when the deferred was completed")
    func pollCompleted() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.succeed(12))
        let completion = try #require(try await value(deferred.poll, as: Effect?.self))
        #expect(try await value(completion, as: Int.self) == 12)
    }

    @Test("poll - should return Option.some when the deferred was failed")
    func pollFailed() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.fail("failure"))
        let completion = try #require(deferred.pollSync())
        #expect(await runExit(completion).shape == #"Failure(Fail("failure"))"#)
    }

    @Test("isDone - should return true when suceeded")
    func isDoneSucceeded() async throws {
        let deferred = Deferred()
        #expect(try await value(deferred.isDone, as: Bool.self) == false)
        _ = try await run(deferred.succeed(1))
        #expect(try await value(deferred.isDone, as: Bool.self))
    }

    @Test("isDone - should return true when failed")
    func isDoneFailed() async throws {
        let deferred = Deferred()
        _ = try await run(deferred.fail("error"))
        #expect(try await value(deferred.isDone, as: Bool.self))
    }

    @Test("completing twice keeps the first completion")
    func completesOnce() async throws {
        let deferred = Deferred()
        #expect(deferred.completeSync(with: .succeed(1)))
        #expect(!deferred.completeSync(with: .succeed(2)))
        #expect(try await value(deferred.die("late"), as: Bool.self) == false)
        #expect(try await value(deferred.awaitValue, as: Int.self) == 1)
    }

    @Test("complete running is uninterruptible once it starts and skips a completed deferred")
    func completeRunning() async throws {
        let deferred = Deferred()
        _ = deferred.completeSync(with: .succeed("first"))
        let log = Log()
        #expect(
            try await value(deferred.complete(running: log.record("ran")), as: Bool.self) == false
        )
        #expect(log.entries.isEmpty)
    }
}
