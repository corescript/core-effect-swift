import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `Effect.test.ts`: `describe("fork options")`, `describe("fork")`,
/// `describe("forkDaemon")`, `describe("forkIn")` and `describe("forkScoped")`.
@Suite("Effect forking")
struct ForkTests {
    private enum Fork: CaseIterable {
        case child, detached, scope, scoped

        func run(_ work: Effect, in scope: Scope, _ options: ForkOptions) -> Effect {
            switch self {
            case .child: work.forkChild(options: options)
            case .detached: work.forkDetached(options: options)
            case .scope: work.fork(in: scope, options: options)
            case .scoped: work.forkScoped(options: options).providingService(Scope.id, scope)
            }
        }
    }

    @Test(
        "defers startup by default and starts synchronously when requested",
        arguments: Fork.allCases,
        [false, true]
    )
    private func startup(_ fork: Fork, startsImmediately: Bool) async throws {
        let release = Deferred()
        let log = Log()
        let scope = Scope()
        let work = log.record("started").andThen(release.awaitValue).andThen(log.record("resumed"))
        let options = ForkOptions(startsImmediately: startsImmediately)
        let effect = fork.run(work, in: scope, options).flatMap(as: Fiber.self) { child in
            let afterFork = log.entries
            return release.succeed(()).andThen(child.join).as(afterFork)
        }
        let afterFork = try Box(
            await Effect.runExit(effect, executor: FIFOExecutor(label: "fork options")).value()
        ).unbox(as: [String].self)
        #expect(afterFork == (startsImmediately ? ["started"] : []))
        #expect(log.entries == ["started", "resumed"])
    }

    @Test(
        "uninterruptible option when forked from a region",
        arguments: [
            (ForkInterruptibility.interruptible, false, true),
            (.uninterruptible, true, false),
            (.inherit, false, false),
            (.inherit, true, true),
        ]
    )
    func interruptibility(
        _ interruptibility: ForkInterruptibility,
        fromInterruptibleRegion: Bool,
        childIsInterruptible: Bool
    ) async throws {
        let release = Deferred()
        let options = ForkOptions(startsImmediately: true, interruptibility: interruptibility)
        let fork = release.awaitValue.as("own result").forkDetached(options: options)
        let child = try await value(
            fromInterruptibleRegion ? fork : fork.uninterruptible,
            as: Fiber.self
        )
        let interrupting = try await forkImmediately(child.interrupt)
        if childIsInterruptible {
            _ = await interrupting.awaitExit()
            #expect(await child.awaitExit().hasInterrupts)
        } else {
            #expect(interrupting.poll() == nil)
            #expect(child.poll() == nil)
            release.open()
            _ = await interrupting.awaitExit()
            #expect(await child.awaitExit().shape == #"Success("own result")"#)
        }
    }

    @Test("an explicitly interruptible region overrides the uninterruptible fork option")
    func interruptibleRegionOverridesOption() async throws {
        let started = Deferred()
        let child = try await value(
            started.succeed(()).andThen(.never).interruptible
                .forkDetached(options: ForkOptions(interruptibility: .uninterruptible)),
            as: Fiber.self
        )
        _ = try await run(started.awaitValue)
        _ = try await run(child.interrupt)
        #expect(await child.awaitExit().hasInterrupts)
    }

    @Test("fork is interrupted with parent")
    func childInterruptedWithParent() async throws {
        let log = Log()
        let immediately = ForkOptions(startsImmediately: true)
        let parent = try await forkImmediately(
            Effect.never.onInterrupt { _ in log.record("child") }
                .forkChild(options: immediately)
                .andThen(.never)
                .onInterrupt { _ in log.record("parent") }
        )
        _ = try await run(parent.interrupt)
        #expect(Set(log.entries) == ["child", "parent"])
    }

    @Test("a parent publishes its exit only after its children have finished")
    func parentWaitsForChildren() async throws {
        let release = Deferred()
        let log = Log()
        let parent = try await forkImmediately(
            release.awaitValue.andThen(log.record("child finalized")).uninterruptible
                .forkChild(options: ForkOptions(startsImmediately: true))
                .andThen(log.record("parent done"))
        )
        #expect(parent.poll() == nil)
        release.open()
        let exit = await parent.awaitExit()
        #expect(exit.isSuccess)
        #expect(log.entries == ["parent done", "child finalized"])
    }

    @Test("forkDaemon is not interrupted with parent")
    func detachedNotInterruptedWithParent() async throws {
        let log = Log()
        let detached = Deferred()
        let parent = try await forkImmediately(
            Effect.never.onInterrupt { _ in log.record("child") }
                .forkDetached(options: ForkOptions(startsImmediately: true))
                .flatMap { detached.succeed($0) }
                .andThen(.never)
                .onInterrupt { _ in log.record("parent") }
        )
        _ = try await run(parent.interrupt)
        #expect(log.entries == ["parent"])
        let child = try await value(detached.awaitValue, as: Fiber.self)
        #expect(child.poll() == nil)
        child.interruptSync(as: nil)
        _ = await child.awaitExit()
    }

    @Test(
        "forkIn does not run work in an already-closed scope",
        arguments: [
            ForkOptions(startsImmediately: true), ForkOptions(interruptibility: .uninterruptible),
        ]
    )
    func forkInClosedScope(_ options: ForkOptions) async throws {
        let scope = Scope()
        _ = try await run(scope.close(.void))
        let log = Log()
        let fiber = try await value(
            log.record("ran").fork(in: scope, options: options),
            as: Fiber.self
        )
        #expect(await fiber.awaitExit().hasInterrupts)
        #expect(log.entries.isEmpty)
    }

    @Test(
        "forkScoped does not run work in an already-closed scope",
        arguments: [
            ForkOptions(startsImmediately: true), ForkOptions(interruptibility: .uninterruptible),
        ]
    )
    func forkScopedClosedScope(_ options: ForkOptions) async throws {
        let scope = Scope()
        _ = try await run(scope.close(.void))
        let log = Log()
        let fiber = try await value(
            log.record("ran").forkScoped(options: options).providingService(Scope.id, scope),
            as: Fiber.self
        )
        #expect(await fiber.awaitExit().hasInterrupts)
        #expect(log.entries.isEmpty)
    }

    @Test("forkIn is interrupted when scope is closed")
    func forkInInterruptedOnClose() async throws {
        let log = Log()
        let scope = Scope()
        _ = try await run(
            Effect.never.onInterrupt { _ in log.record("interrupted") }
                .fork(in: scope, options: ForkOptions(startsImmediately: true))
        )
        _ = try await run(scope.close(.void))
        #expect(log.entries == ["interrupted"])
    }

    @Test("forkScoped is interrupted when scope is closed")
    func forkScopedInterruptedOnClose() async throws {
        let log = Log()
        let scope = Scope()
        _ = try await run(
            Effect.never.onInterrupt { _ in log.record("interrupted") }
                .forkScoped(options: ForkOptions(startsImmediately: true))
                .providingService(Scope.id, scope)
        )
        _ = try await run(scope.close(.void))
        #expect(log.entries == ["interrupted"])
    }

    @Test("forkIn does not wait for the fiber that closes a parallel scope")
    func parallelCloseSkipsCloser() async throws {
        let scope = Scope(strategy: .parallel)
        let sibling = try await value(Effect.never.fork(in: scope), as: Fiber.self)
        let closer = try await value(
            scope.close(.void).as("closed").fork(in: scope),
            as: Fiber.self
        )
        #expect(await closer.awaitExit().shape == #"Success("closed")"#)
        #expect(await sibling.awaitExit().hasInterrupts)
    }

    @Test("a fiber forked into a scope leaves it when it finishes")
    func finishedFiberLeavesScope() async throws {
        let scope = Scope()
        let log = Log()
        let fiber = try await value(log.record("ran").fork(in: scope), as: Fiber.self)
        _ = await fiber.awaitExit()
        _ = try await run(scope.close(.void))
        #expect(log.entries == ["ran"])
    }

    @Test("forked fibers inherit the context")
    func childInheritsContext() async throws {
        let effect = Effect.service("Config").forkChild().flatMap(as: Fiber.self) { $0.join }
            .providingService("Config", "parent")
        #expect(try await value(effect, as: String.self) == "parent")
    }
}
