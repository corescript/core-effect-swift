import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Fiber.test.ts`.
@Suite("Fiber")
struct FiberTests {
    private enum Wait: CaseIterable {
        case await, join, awaitAll

        func on(_ fiber: Fiber) -> Effect {
            switch self {
            case .await: fiber.await
            case .join: fiber.join
            case .awaitAll: Fiber.awaitAll([fiber])
            }
        }
    }

    @Test(
        "cancellation does not interrupt an independently owned fiber",
        arguments: Wait.allCases
    )
    private func waitCancellation(_ wait: Wait) async throws {
        let release = Deferred()
        let observed = try await value(release.awaitValue.forkDetached(), as: Fiber.self)
        let waiter = try await forkImmediately(wait.on(observed))
        _ = try await run(waiter.interrupt)
        #expect(await waiter.awaitExit().hasInterrupts)
        #expect(observed.poll() == nil)
        _ = release.completeSync(with: .succeed(42))
        #expect(await observed.awaitExit().shape == "Success(42)")
    }

    @Test("IDs are unique and increase in creation order")
    func monotonicIDs() async throws {
        let first = Effect.runFork(.void)
        let second = Effect.runFork(.void)
        #expect(second.id > first.id)
        let id = try await value(Effect.fiberID, as: Int.self)
        #expect(id > second.id)
    }

    @Test("the current fiber is bound while it runs")
    func currentFiber() async throws {
        let ids = try await value(
            Effect.withFiber { fiber in .sync { [fiber.id, Fiber.current?.id ?? -1] } },
            as: [Int].self
        )
        #expect(ids[0] == ids[1])
        #expect(Fiber.current == nil)
    }

    @Test("runIn does not wait for the fiber that closes the scope")
    func closerInItsOwnScope() async throws {
        let scope = Scope()
        let fiber = try await value(scope.close(.void).as("closed").fork(in: scope), as: Fiber.self)
        #expect(await fiber.awaitExit().shape == #"Success("closed")"#)
    }

    @Test("notifies all observers when an observer cancels during exit")
    func observerCancelsDuringExit() async {
        let fiber = Effect.runFork(.never)
        let log = Log()
        let cancel = Ref(())
        let remove = fiber.addObserver { _ in
            log.append("1")
            (cancel.getSync() as? @Sendable () -> Void)?()
        }
        cancel.setSync(remove)
        fiber.addObserver { _ in log.append("2") }
        fiber.interruptSync(as: nil)
        _ = await fiber.awaitExit()
        #expect(log.entries == ["1", "2"])
    }

    @Test("stops notifying an observer once it is removed")
    func removedObserver() async {
        let fiber = Effect.runFork(.never)
        let log = Log()
        let removals = (0..<3).map { index in fiber.addObserver { _ in log.append("\(index)") } }
        removals[1]()
        removals[1]()
        fiber.interruptSync(as: nil)
        _ = await fiber.awaitExit()
        #expect(log.entries == ["0", "2"])
    }

    @Test("an observer added after the fiber finished is called at once")
    func lateObserver() async {
        let fiber = Effect.runFork(.succeed(1))
        _ = await fiber.awaitExit()
        let log = Log()
        fiber.addObserver { log.append($0.shape) }
        #expect(log.entries == ["Success(1)"])
    }

    @Test("joinAll leaves other joins running when one is interrupted")
    func joinAllInterrupted() async throws {
        let latch = Deferred()
        let fibers = try await [1, 2].asyncMap { number in
            try await value(latch.awaitValue.as(number).forkDetached(), as: Fiber.self)
        }
        let interrupted = try await forkImmediately(Fiber.joinAll(fibers))
        let kept = try await forkImmediately(Fiber.joinAll(fibers))
        _ = try await run(interrupted.interrupt)
        latch.open()
        let values = try Box(await kept.awaitExit().value()).unbox(as: [Any].self)
        #expect(values.compactMap { $0 as? Int } == [1, 2])
    }

    @Test("joinAll fails as soon as one fiber fails")
    func joinAllFailsFast() async throws {
        let never = try await value(Effect.never.forkDetached(), as: Fiber.self)
        let failing = try await value(Effect.fail("boom").forkDetached(), as: Fiber.self)
        let exit = await runExit(Fiber.joinAll([never, failing]))
        #expect(exit.shape == #"Failure(Fail("boom"))"#)
        never.interruptSync(as: nil)
    }

    @Test("interruptAll awaits fibers passed as a one-shot iterable")
    func interruptAllAwaits() async throws {
        let latch = Deferred()
        let log = Log()
        let fiber = try await forkImmediately(
            Effect.never.onInterrupt { _ in latch.awaitValue.andThen(log.record("cleaned")) }
        )
        _ = Effect.runFork(Effect.yieldNow.andThen(latch.succeed(())))
        _ = try await run(Fiber.interruptAll([fiber]))
        #expect(log.entries == ["cleaned"])
    }

    @Test("interruptAllAs awaits fibers passed as a one-shot iterable")
    func interruptAllAsAwaits() async throws {
        let latch = Deferred()
        let log = Log()
        let fiber = try await forkImmediately(
            Effect.never.onInterrupt { _ in latch.awaitValue.andThen(log.record("cleaned")) }
        )
        _ = Effect.runFork(Effect.yieldNow.andThen(latch.succeed(())))
        _ = try await run(Fiber.interruptAll([fiber], as: 0))
        #expect(log.entries == ["cleaned"])
        #expect(fiber.poll()?.cause?.interruptors == [0])
    }

    @Test("keeps a finalizer's defect when an interrupted fiber waits for a child")
    func finalizerDefectWithChild() async throws {
        let finalizer = Effect.void.forkChild(
            options: ForkOptions(interruptibility: .uninterruptible)
        )
        .andThen(.die("boom"))
        let fiber = try await forkImmediately(Effect.never.ensuring(finalizer))
        _ = try await run(fiber.interrupt)
        let exit = await fiber.awaitExit()
        #expect(exit.hasInterrupts)
        #expect(exit.cause?.firstDefect as? String == "boom")
    }

    @Test("delivers a synchronous self-interrupt instead of completing to success")
    func selfInterrupt() async throws {
        let child = try await forkImmediately(
            .sync {
                Fiber.current?.interruptSync(as: nil)
                return 42
            }
        )
        #expect(await child.awaitExit().hasInterrupts)
    }

    @Test("runs an async interrupt finalizer exactly once, in order")
    func asyncInterruptFinalizerOnce() async throws {
        let log = Log()
        let child = try await forkImmediately(
            Effect.suspend {
                Fiber.current?.interruptSync(as: nil)
                log.append("acquired")
                return .void
            }
            .onInterrupt { _ in
                log.record("finalizer-start").andThen(.yieldNow).andThen(
                    log.record("finalizer-end")
                )
            }
            .andThen(log.record("after"))
        )
        let exit = await child.awaitExit()
        #expect(exit.hasInterrupts)
        #expect(log.entries == ["acquired", "finalizer-start", "finalizer-end"])
    }

    @Test("awaitExit returns the exit to Swift callers")
    func awaitExitFromSwift() async {
        let fiber = Effect.runFork(Effect.yieldNow.as("done"))
        #expect(await fiber.awaitExit().shape == #"Success("done")"#)
        #expect(fiber.poll()?.shape == #"Success("done")"#)
    }

    @Test("interruptFork interrupts without waiting")
    func interruptForkDoesNotWait() async throws {
        let release = Deferred()
        let started = Deferred()
        let fiber = try await forkImmediately(
            started.succeed(()).andThen(release.awaitValue).uninterruptible
        )
        _ = try await run(started.awaitValue)
        _ = try await run(fiber.interruptFork)
        #expect(fiber.poll() == nil)
        release.open()
        #expect(await fiber.awaitExit().hasInterrupts)
    }
}

extension Array {
    /// The results of `transform` applied to each element, in order, one at a time.
    func asyncMap<Result>(_ transform: (Element) async throws -> Result) async rethrows -> [Result]
    {
        var results: [Result] = []
        for element in self { results.append(try await transform(element)) }
        return results
    }
}
