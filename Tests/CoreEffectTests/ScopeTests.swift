import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Scope.test.ts`, plus the CS-0001 §5 contract.
@Suite("Scope")
struct ScopeTests {
    @Test("runs finalizers one at a time in reverse registration order by default")
    func reverseOrder() async throws {
        let started = Deferred()
        let resume = Deferred()
        let log = Log()
        let closing = try await forkImmediately(
            .scoped(
                Effect.scope.flatMap(as: Scope.self) { $0.addFinalizer(log.record("scope")) }
                    .andThen(.addFinalizer { _ in log.record("effect") })
                    .andThen(
                        .acquireRelease(acquire: .void) { _, _ in
                            started.succeed(()).andThen(resume.awaitValue).andThen(
                                log.record("release")
                            )
                        }
                    )
            )
        )
        _ = try await run(started.awaitValue)
        let whileBlocked = log.entries
        resume.open()
        _ = await closing.awaitExit()
        #expect(whileBlocked.isEmpty)
        #expect(log.entries == ["release", "effect", "scope"])
    }

    @Test("parallel finalization executes finalizers in parallel")
    func parallelFinalizers() async throws {
        let scope = Scope(strategy: .parallel)
        let barrier = (0..<3).map { _ in Deferred() }
        for (index, arrived) in barrier.enumerated() {
            let others = barrier.enumerated().filter { $0.offset != index }.map(\.element)
            _ = try await run(
                scope.addFinalizer(arrived.succeed(()).andThen(.all(others.map(\.awaitValue))))
            )
        }
        _ = try await run(scope.close(.void))
        #expect(barrier.allSatisfy { $0.pollSync() != nil })
    }

    @Test(
        "parallelN finalization runs at most N finalizers at once",
        arguments: [1, 2]
    )
    func parallelNFinalizers(_ limit: Int) async throws {
        let scope = Scope(strategy: .parallelN(limit))
        let running = Ref(0)
        let peak = Ref(0)
        for _ in 0..<6 {
            _ = try await run(
                scope.addFinalizer(
                    running.updateAndGet { ($0 as! Int) + 1 }
                        .flatMap(as: Int.self) { now in peak.update { max($0 as! Int, now) } }
                        .andThen(.yieldNow)
                        .andThen(running.update { ($0 as! Int) - 1 })
                )
            )
        }
        _ = try await run(scope.close(.void))
        #expect((peak.getSync() as? Int).map { $0 <= limit } == true)
    }

    @Test(
        "interrupted close completes direct close after interruption",
        arguments: [ExecutionStrategy.sequential, .parallel]
    )
    func interruptedClose(_ strategy: ExecutionStrategy) async throws {
        let scope = Scope(strategy: strategy)
        let started = Deferred()
        let otherStarted = Deferred()
        let release = Deferred()
        let log = Log()
        let parallel = strategy == .parallel
        _ = try await run(
            scope.addFinalizer(
                (parallel ? otherStarted.succeed(()).andThen(release.awaitValue) : .void)
                    .andThen(log.record("second"))
            )
        )
        _ = try await run(
            scope.addFinalizer(
                started.succeed(()).andThen(release.awaitValue).andThen(log.record("first"))
            )
        )
        let closing = try await forkImmediately(scope.close(.void))
        _ = try await run(started.awaitValue)
        if parallel { _ = try await run(otherStarted.awaitValue) }
        let interrupting = try await forkImmediately(closing.interrupt)
        #expect(interrupting.poll() == nil)
        release.open()
        _ = await interrupting.awaitExit()
        _ = await closing.awaitExit()
        _ = try await run(scope.close(.void))
        #expect(log.entries.sorted() == ["first", "second"])
    }

    @Test(
        "finalizers that throw: continues and awaits remaining finalizers after a throw",
        arguments: [ExecutionStrategy.sequential, .parallel]
    )
    func throwingFinalizer(_ strategy: ExecutionStrategy) async throws {
        let scope = Scope(strategy: strategy)
        let log = Log()
        let fifo = FIFOExecutor(label: "scope")
        _ = try await run(scope.addFinalizer(Effect.yieldNow.andThen(log.record("remaining"))))
        _ = try await run(
            scope.addFinalizerExit { _ in
                log.append("throwing")
                throw TestError("release")
            }
        )
        let exit = await Effect.runExit(scope.close(.void).exit, executor: fifo)
        #expect(log.entries == ["throwing", "remaining"])
        #expect((try exit.value() as? Exit)?.shape == "Failure(Die(TestError(release)))")
    }

    @Test("a sole throwing finalizer keeps the scoped effect's failure")
    func soleThrowingFinalizer() async {
        let exit = await runExit(
            .scoped(
                Effect.scope.flatMap(as: Scope.self) { scope in
                    scope.addFinalizerExit { _ in throw TestError("release") }
                }
                .andThen(.fail("error"))
            )
        )
        #expect(exit.shape == #"Failure(Die("error"), Die(TestError(release)))"#)
    }

    @Test("adding a finalizer to a closed scope runs it at once with the closing exit")
    func addToClosedScope() async throws {
        let scope = Scope()
        _ = try await run(scope.close(.fail("closed")))
        let seen = Ref(())
        _ = try await run(scope.addFinalizerExit { seen.set($0) })
        #expect((seen.getSync() as? Exit)?.shape == #"Failure(Fail("closed"))"#)
        #expect(scope.isClosed)
    }

    @Test("closing a scope twice runs its finalizers once")
    func closeTwice() async throws {
        let scope = Scope()
        let log = Log()
        _ = try await run(scope.addFinalizer(log.record("closed")))
        _ = try await run(scope.close(.void))
        _ = try await run(scope.close(.void))
        #expect(log.entries == ["closed"])
    }

    @Test("fork closing the parent closes the child with the parent's exit only once")
    func childClosedWithParent() async throws {
        let parent = Scope()
        let child = try await value(parent.fork(), as: Scope.self)
        let exits = Ref([String]())
        _ = try await run(
            child.addFinalizerExit { exit in exits.update { ($0 as! [String]) + [exit.shape] } }
        )
        _ = try await run(parent.close(.fail("parent failed")))
        _ = try await run(child.close(.void))
        #expect(exits.getSync() as? [String] == [#"Failure(Fail("parent failed"))"#])
    }

    @Test("fork closing a child removes it from the parent")
    func closingChildDetaches() async throws {
        let parent = Scope()
        let child = try await value(parent.fork(), as: Scope.self)
        let log = Log()
        _ = try await run(child.addFinalizer(log.record("child")))
        _ = try await run(child.close(.void))
        _ = try await run(parent.close(.void))
        #expect(log.entries == ["child"])
    }

    @Test("a child forked from a closed scope is closed with its exit")
    func forkClosedScope() async throws {
        let parent = Scope()
        _ = try await run(parent.close(.fail("done")))
        let child = try await value(parent.fork(strategy: .parallel), as: Scope.self)
        #expect(child.isClosed)
        #expect(child.strategy == .parallel)
    }

    @Test("an interrupted close does not leave the child in its parent")
    func interruptedChildClose() async throws {
        let parent = Scope()
        let child = try await value(parent.fork(), as: Scope.self)
        let entered = Deferred()
        let release = Deferred()
        let log = Log()
        _ = try await run(
            child.addFinalizer(
                entered.succeed(()).andThen(release.awaitValue).andThen(log.record("child"))
            )
        )
        let closing = try await forkImmediately(child.close(.void))
        _ = try await run(entered.awaitValue)
        let interrupting = try await forkImmediately(closing.interrupt)
        release.open()
        _ = await interrupting.awaitExit()
        _ = try await run(parent.close(.void))
        #expect(log.entries == ["child"])
        #expect(child.isClosed)
    }

    @Test("Effect.scope dies outside a scope")
    func scopeOutsideScoped() async {
        let exit = await runExit(Effect.scope)
        #expect(
            exit.cause?.firstDefect as? MissingServiceDefect == MissingServiceDefect(id: Scope.id)
        )
    }
}
