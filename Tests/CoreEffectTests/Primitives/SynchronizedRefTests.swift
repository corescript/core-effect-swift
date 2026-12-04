import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/SynchronizedRef.test.ts` and
/// `SynchronizedRef.modifySomeEffect.test.ts`.
@Suite("SynchronizedRef")
struct SynchronizedRefTests {
    private enum State: Sendable, Equatable {
        case active, changed, closed
    }

    private let current = "value"
    private let update = "new value"

    @Test("get")
    func get() async throws {
        let ref = try await value(SynchronizedRef.make(current), as: SynchronizedRef.self)
        #expect(try await value(ref.get, as: String.self) == current)
    }

    @Test("getAndUpdateEffect - happy path")
    func getAndUpdateEffect() async throws {
        let ref = SynchronizedRef(current)
        let update = update
        #expect(
            try await value(ref.getAndUpdate(effect: { _ in .succeed(update) }), as: String.self)
                == current
        )
        #expect(ref.getSync() as? String == update)
    }

    @Test("getAndUpdateEffect - with failure")
    func getAndUpdateEffectFailure() async throws {
        let ref = SynchronizedRef(current)
        let exit = await runExit(ref.getAndUpdate(effect: { _ in .fail("failure") }))
        #expect(exit.shape == #"Failure(Fail("failure"))"#)
        #expect(ref.getSync() as? String == current)
    }

    @Test("getAndUpdateSomeEffect - happy path")
    func getAndUpdateSomeEffect() async throws {
        let ref = SynchronizedRef(State.active)
        let result = try await value(
            ref.getAndUpdateSome(effect: { state in
                .succeed((state as? State == .closed ? Optional(State.changed) : nil) as Any)
            }),
            as: State.self
        )
        #expect(result == .active)
        #expect(ref.getSync() as? State == .active)
    }

    @Test("getAndUpdateSomeEffect - twice")
    func getAndUpdateSomeEffectTwice() async throws {
        let ref = SynchronizedRef(State.active)
        let first = try await value(
            ref.getAndUpdateSome(effect: { state in
                .succeed((state as? State == .active ? Optional(State.changed) : nil) as Any)
            }),
            as: State.self
        )
        let second = try await value(
            ref.getAndUpdateSome(effect: { state in
                switch state as? State {
                case .closed: .succeed(Optional(State.active) as Any)
                case .changed: .succeed(Optional(State.closed) as Any)
                default: .succeed(State?.none as Any)
                }
            }),
            as: State.self
        )
        #expect(first == .active)
        #expect(second == .changed)
        #expect(ref.getSync() as? State == .closed)
    }

    @Test("getAndUpdateSomeEffect - with failure")
    func getAndUpdateSomeEffectFailure() async throws {
        let ref = SynchronizedRef(State.active)
        let exit = await runExit(
            ref.getAndUpdateSome(effect: { state in
                state as? State == .active ? .fail("failure") : .succeed(State?.none as Any)
            })
        )
        #expect(exit.shape == #"Failure(Fail("failure"))"#)
    }

    @Test("getAndUpdateSomeEffect - interrupt parent fiber and update")
    func interruptParentAndUpdate() async throws {
        let deferred = Deferred()
        let latch = Deferred()
        let makeAndWait = deferred.complete(running: SynchronizedRef.make(State.active))
            .andThen(latch.awaitValue)
        let fiber = try await forkImmediately(makeAndWait)
        let ref = try await value(deferred.awaitValue, as: SynchronizedRef.self)
        _ = try await run(fiber.interrupt)
        let result = try await value(
            ref.updateAndGet(effect: { _ in .succeed(State.closed) }),
            as: State.self
        )
        #expect(result == .closed)
    }

    @Test("getAndUpdateSome updates the backing ref")
    func getAndUpdateSome() async throws {
        let ref = SynchronizedRef(1)
        #expect(try await value(ref.getAndUpdateSome { ($0 as! Int) + 1 }, as: Int.self) == 1)
        #expect(ref.getSync() as? Int == 2)
    }

    @Test("supports callback-only currying")
    func modifySomeEffectStores() async throws {
        let ref = SynchronizedRef(1)
        let result = try await value(
            ref.modifySome(effect: { value in .succeed(("updated", Optional((value as! Int) + 1))) }
            ),
            as: String.self
        )
        #expect(result == "updated")
        #expect(ref.getSync() as? Int == 2)
    }

    @Test("preserves the value for Option.none")
    func modifySomeEffectKeeps() async throws {
        let ref = SynchronizedRef(1)
        let result = try await value(
            ref.modifySome(effect: { _ in .succeed(("unchanged", Int?.none)) }),
            as: String.self
        )
        #expect(result == "unchanged")
        #expect(ref.getSync() as? Int == 1)
    }

    @Test("effectful updates run one at a time")
    func updatesAreSerialized() async throws {
        let ref = SynchronizedRef(0)
        let increment = ref.update(effect: { value in
            Effect.yieldNow.as((value as! Int) + 1)
        })
        _ = try await run(.all(Array(repeating: increment, count: 100), concurrency: .unbounded))
        #expect(ref.getSync() as? Int == 100)
    }

    @Test("modify stores the second element and succeeds with the first")
    func modify() async throws {
        let ref = SynchronizedRef(1)
        #expect(
            try await value(ref.modify { ("result", ($0 as! Int) * 10) }, as: String.self)
                == "result"
        )
        let effectful = ref.modify(effect: { value in .succeed(((value as! Int) + 1, 0)) })
        #expect(try await value(effectful, as: Int.self) == 11)
        #expect(ref.getSync() as? Int == 0)
        #expect(await runExit(ref.modify(effect: { _ in .succeed(1) })).hasDefects)
    }
}
