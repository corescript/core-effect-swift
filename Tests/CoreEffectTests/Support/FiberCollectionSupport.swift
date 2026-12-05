import CoreEffect
import CoreEffectTesting
import Testing

/// Creates a fiber collection with `make`, its scope being `scope`, and returns it.
func make<Collection>(
    _ make: Effect,
    in scope: Scope,
    as type: Collection.Type
) async throws -> Collection {
    try await value(make.providingService(Scope.id, scope), as: Collection.self)
}

/// Whether `effect` ends without suspending.
///
/// A fiber runs it at once until it would first suspend, and is interrupted if it has not ended.
func endsAtOnce(_ effect: Effect) async throws -> Bool {
    let fiber = try await forkImmediately(effect)
    let ended = fiber.poll() != nil
    fiber.interruptSync(as: nil)
    return ended
}

/// An effect that joins `fiber` and succeeds with whether the `Bool` in `flag` was set before
/// and after.
func flagAroundJoin(_ flag: Ref, _ fiber: Fiber) -> Effect {
    flag.get.flatMap(as: Bool.self) { before in
        fiber.join.andThen(flag.get).map(as: Bool.self) { [before, $0] }
    }
}

/// An effect that advances the test clock by `step` twice and succeeds with whether `fiber` had
/// ended after each advance.
func endsAfterAdvancing(_ fiber: Fiber, twiceBy step: Duration) -> Effect {
    TestClock.advance(by: step).map { _ in fiber.poll() != nil }.flatMap(as: Bool.self) { first in
        TestClock.advance(by: step).map { _ in [first, fiber.poll() != nil] }
    }
}

extension Ref {
    /// An effect that adds one to the `Int` the ref holds.
    var increment: Effect {
        update { try Box($0).unbox(as: Int.self) + 1 }
    }

    /// The `Int` the ref holds, read at once.
    var intValue: Int? {
        getSync() as? Int
    }
}

/// A fiber that runs until it is interrupted, then counts its cleanup, as upstream's
/// `makeWorker` in the FiberMap and FiberHandle tests.
struct IdleWorker {
    let fiber: Fiber
    let cleanups: Ref

    init() async throws {
        let ready = Deferred()
        let cleanups = Ref(0)
        fiber = try await forkImmediately(
            ready.succeed(()).andThen(.never).ensuring(cleanups.increment)
        )
        _ = try await run(ready.awaitValue)
        self.cleanups = cleanups
    }
}

/// Checks that a collection registers a fiber it starts at once even when that fiber
/// interrupts the fiber starting it, so that closing `scope` interrupts it and waits for its
/// cleanup, as upstream's `assertRegistersDuringStartup` (`test/utils/forkRegistration.ts`).
///
/// `fork` must start `work` at once in a collection made in `scope`.
func assertRegistersDuringStartup(
    _ fork: @escaping @Sendable (_ work: Effect, _ scope: Scope) -> Effect
) async throws {
    let scope = Scope()
    let (started, cleaning, release) = (Deferred(), Deferred(), Deferred())
    let forker = try await forkImmediately(
        Effect.withFiber { parent in
            let work = Effect.withFiber { child in
                started.succeed(child).andThen(.sync { parent.interruptSync(as: child.id) })
            }
            .andThen(.never)
            .ensuring(cleaning.succeed(()).andThen(release.awaitValue))
            return fork(work, scope)
        }
    )
    let child = try await value(started.awaitValue, as: Fiber.self)
    #expect(await forker.wasInterrupted)
    #expect(child.poll() == nil)
    let closing = try await forkImmediately(scope.close(.void))
    _ = try await run(cleaning.awaitValue)
    #expect(closing.poll() == nil)
    release.open()
    _ = try await run(closing.join)
    #expect(await child.wasInterrupted)
}
