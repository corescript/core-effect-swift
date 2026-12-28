import CoreEffect
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Ref.test.ts`.
@Suite("Ref")
struct RefTests {
    private enum State: Equatable {
        case active, changed, closed
    }

    private static let current = "value"
    private static let update = "new value"

    @Test("get returns the current value")
    func get() async throws {
        #expect(try await value(Ref(Self.current).get, as: String.self) == Self.current)
    }

    @Test("getAndSet returns the previous value and stores the replacement")
    func getAndSet() async throws {
        let ref = try await value(Ref.make(Self.current), as: Ref.self)
        #expect(try await value(ref.getAndSet(Self.update), as: String.self) == Self.current)
        #expect(ref.getSync() as? String == Self.update)
    }

    @Test("getAndUpdate returns the previous value and stores the computed value")
    func getAndUpdate() async throws {
        let ref = Ref(Self.current)
        #expect(
            try await value(ref.getAndUpdate { _ in Self.update }, as: String.self) == Self.current
        )
        #expect(ref.getSync() as? String == Self.update)
    }

    @Test("set stores the provided value")
    func set() async throws {
        let ref = Ref(Self.current)
        _ = try await run(ref.set(Self.update))
        #expect(try await value(ref.get, as: String.self) == Self.update)
    }

    @Test("update stores the computed value")
    func update() async throws {
        let ref = Ref(Self.current)
        _ = try await run(ref.update { _ in Self.update })
        #expect(ref.getSync() as? String == Self.update)
    }

    @Test("updateAndGet stores and returns the computed value")
    func updateAndGet() async throws {
        let ref = Ref(Self.current)
        #expect(
            try await value(ref.updateAndGet { _ in Self.update }, as: String.self) == Self.update
        )
    }

    @Test("updateSome leaves state unchanged when no transition matches")
    func updateSomeUnchanged() async throws {
        let ref = Ref(State.active)
        _ = try await run(ref.updateSome { ($0 as? State) == .closed ? State.changed : nil })
        #expect(ref.getSync() as? State == .active)
    }

    @Test("updateSome applies matching transitions to the stored state")
    func updateSomeTransitions() async throws {
        let ref = Ref(State.active)
        let transition: @Sendable (Any) -> Any? = { state in
            switch state as? State {
            case .active: State.changed
            case .changed: State.closed
            default: nil
            }
        }
        _ = try await run(ref.updateSome(transition))
        #expect(ref.getSync() as? State == .changed)
        _ = try await run(ref.updateSome(transition))
        #expect(ref.getSync() as? State == .closed)
    }

    @Test("modify returns a result while storing the new value")
    func modify() async throws {
        let ref = Ref(Self.current)
        #expect(
            try await value(ref.modify { _ in ("hello", Self.update) }, as: String.self) == "hello"
        )
        #expect(ref.getSync() as? String == Self.update)
    }

    @Test("modifySome - once")
    func modifySomeOnce() async throws {
        let ref = Ref(State.active)
        let result = try await value(
            ref.modifySome { state in
                (state as? State) == .closed
                    ? ("active", State.active) : ("state does not change", nil)
            },
            as: String.self
        )
        #expect(result == "state does not change")
        #expect(ref.getSync() as? State == .active)
    }

    @Test("modifySome returns a result while applying matching transitions")
    func modifySomeTransitions() async throws {
        let ref = Ref(State.active)
        let transition: @Sendable (Any) -> (Any, Any?) = { state in
            switch state as? State {
            case .active: ("changed", State.changed)
            case .changed: ("closed", State.closed)
            default: ("state does not change", nil)
            }
        }
        #expect(try await value(ref.modifySome(transition), as: String.self) == "changed")
        #expect(try await value(ref.modifySome(transition), as: String.self) == "closed")
    }

    @Test("updates are atomic under concurrent fibers")
    func atomicUpdates() async throws {
        let ref = Ref(0)
        let increments = Array(repeating: ref.update { ($0 as! Int) + 1 }, count: 1_000)
        _ = try await run(.all(increments, concurrency: .unbounded))
        #expect(ref.getSync() as? Int == 1_000)
    }

    @Test("a throwing transform is a defect and leaves the value unchanged")
    func throwingTransform() async {
        let ref = Ref(1)
        let exit = await runExit(ref.update { _ in throw TestError("boom") })
        #expect(exit.shape == "Failure(Die(TestError(boom)))")
        #expect(ref.getSync() as? Int == 1)
    }
}
