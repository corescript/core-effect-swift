import Effect
import Testing

private enum State: Equatable {
    case active
    case changed
    case closed
}

/// Typed `SynchronizedRef`, ported from Effect 4.1.7 `packages/effect/test/SynchronizedRef.test.ts`
/// and `SynchronizedRef.modifySomeEffect.test.ts`: the erased tests cover the serialization;
/// these cover what the types add, the value type, the typed failure of an effectful update and
/// the requirements it propagates.
@Suite("SynchronizedRef (typed)")
struct SynchronizedRefTests {
    @Test("get")
    func get() async throws {
        let value = SynchronizedRef<String>.make("value").flatMap(\.get)
        #expect(try await Effect.run(value) == "value")
    }

    @Test("getAndUpdateEffect - happy path")
    func getAndUpdateEffect() async throws {
        let ref = SynchronizedRef("value")
        let previous = ref.getAndUpdate(effect: { _ in Effect.succeed("new value") })
        #expect(try await Effect.run(previous) == "value")
        #expect(ref.getSync() == "new value")
    }

    @Test("getAndUpdateEffect - with failure")
    func getAndUpdateEffectFailure() async {
        let ref = SynchronizedRef("value")
        let failing: Effect<String, TestError, NoRequirements> = ref.getAndUpdate(effect: { _ in
            .fail(TestError("failure"))
        })
        #expect(await runExit(failing).cause?.firstError == TestError("failure"))
        #expect(ref.getSync() == "value")
    }

    @Test("getAndUpdateSomeEffect - happy path")
    func getAndUpdateSomeEffect() async throws {
        let ref = SynchronizedRef(State.active)
        let previous = ref.getAndUpdateSome(effect: { state in
            Effect.succeed(state == .closed ? State.changed : nil)
        })
        #expect(try await Effect.run(previous) == .active)
        #expect(ref.getSync() == .active)
    }

    @Test("getAndUpdateSomeEffect - twice")
    func getAndUpdateSomeEffectTwice() async throws {
        let ref = SynchronizedRef(State.active)
        let first = ref.getAndUpdateSome(effect: { state in
            Effect.succeed(state == .active ? State.changed : nil)
        })
        let second = ref.getAndUpdateSome(effect: { state in
            switch state {
            case .closed: Effect.succeed(State.active)
            case .changed: Effect.succeed(State.closed)
            case .active: Effect.succeed(nil)
            }
        })
        #expect(try await Effect.run(first) == .active)
        #expect(try await Effect.run(second) == .changed)
        #expect(ref.getSync() == .closed)
    }

    @Test("getAndUpdateSomeEffect - with failure")
    func getAndUpdateSomeEffectFailure() async {
        let ref = SynchronizedRef(State.active)
        let failing = ref.getAndUpdateSome(effect: { state in
            state == .active
                ? Effect<State?, TestError, NoRequirements>.fail(TestError("failure"))
                : .succeed(nil)
        })
        #expect(await runExit(failing).cause?.firstError == TestError("failure"))
        #expect(ref.getSync() == .active)
    }

    @Test("getAndUpdateSome updates the backing ref")
    func getAndUpdateSome() async throws {
        let ref = SynchronizedRef(1)
        #expect(try await Effect.run(ref.getAndUpdateSome { $0 + 1 }) == 1)
        #expect(try await Effect.run(ref.get) == 2)
    }

    @Test("supports callback-only currying")
    func modifySomeEffect() async throws {
        let ref = SynchronizedRef(1)
        let result = ref.modifySome(effect: { value in Effect.succeed(("updated", value + 1)) })
        #expect(try await Effect.run(result) == "updated")
        #expect(ref.getSync() == 2)
    }

    @Test("preserves the value for Option.none")
    func modifySomeEffectNone() async throws {
        let ref = SynchronizedRef(1)
        let result = ref.modifySome(effect: { _ in Effect.succeed(("unchanged", Int?.none)) })
        #expect(try await Effect.run(result) == "unchanged")
        #expect(ref.getSync() == 1)
    }

    @Test("an effectful update needs the services its effect needs")
    func effectfulUpdateRequirements() async throws {
        let ref = SynchronizedRef(10)
        let added: Effect<Int, Never, any ProvidesStep> = ref.updateAndGet(effect: { value in
            Effect.step.map { value + $0 }
        })
        let modified: Effect<String, Never, any ProvidesStep> = ref.modify(effect: { value in
            Effect.step.map { step in ("was \(value)", value * step) }
        })
        #expect(try await Effect.run(added.providingService(StepService.self, 5)) == 15)
        #expect(try await Effect.run(modified.providingService(StepService.self, 2)) == "was 15")
        #expect(ref.getSync() == 30)
    }

    @Test("plain updates keep the value type, an optional one included")
    func plainUpdates() async throws {
        let ref = SynchronizedRef<Int?>(1)
        #expect(try await Effect.run(ref.updateSomeAndGet { _ in .some(nil) }) == nil)
        #expect(try await Effect.run(ref.updateSome { _ in nil }.andThen(ref.get)) == nil)
        #expect(try await Effect.run(ref.setAndGet(3)) == 3)
        #expect(try await Effect.run(ref.modify { value in (value, 4) }) == 3)
        #expect(
            try await Effect.run(ref.updateSome(effect: { _ in Effect.succeed(.some(nil)) }))
                == ()
        )
        #expect(ref.getSync() == nil)
    }
}
