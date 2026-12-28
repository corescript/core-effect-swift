import Effect
import Testing

/// `self` in effect blocks of methods: an `@EffectFn` body uses `self` implicitly where the
/// method's own body could, and a block that captures `[self]` lets every continuation do so.
@Suite("End to end: self in methods")
struct EndToEndSelfTests {
    @Test("An @EffectFn method of a class uses self implicitly")
    func classMethod() async throws {
        let screen = Screen()
        #expect(try await Effect.run(screen.readLabel()) == screen.plainReadLabel())
        #expect(try await Effect.run(screen.shout()) == screen.plainShout())
    }

    @Test("A block in a class method that captures [self] uses self in every continuation")
    func capturedSelf() async throws {
        let screen = Screen()
        #expect(try await Effect.run(screen.twice()) == screen.plainShout() + screen.label)
    }

    @Test("An @EffectFn method of an actor reads its constant properties implicitly")
    func actorMethod() async throws {
        let store = Store()
        #expect(try await Effect.run(await store.describe()) == "store:store")
    }

    @Test("A mutating @EffectFn method reads self as it was when the method was called")
    func mutatingMethod() async throws {
        var counter = Counter()
        let effect = counter.snapshot()
        counter.count = 100
        #expect(try await Effect.run(effect) == 2)
    }

    @Test("A static @EffectFn method uses the type's static members implicitly")
    func staticMethod() async throws {
        #expect(try await Effect.run(Screen.make()) == Screen.prefix + "!")
    }
}

private final class Screen: Sendable {
    static let prefix = "screen"
    let label = "ready"

    @EffectFn
    func readLabel() -> Effect<String, Never, NoRequirements> {
        return #yield(Effect.succeed(label))
    }

    func plainReadLabel() -> String {
        label
    }

    func plainShout() -> String {
        exclaim(label) + exclaim(label)
    }

    func twice() -> Effect<String, Never, NoRequirements> {
        #effect { [self] in
            let first = #yield(shout())
            if first.isEmpty {
                return label
            }
            return first + label
        }
    }

    func exclaim(_ text: String) -> String {
        text + "!"
    }

    @EffectFn
    static func make() -> Effect<String, Never, NoRequirements> {
        let name = #yield(Effect.succeed(prefix))
        return name + "!"
    }
}

extension Screen {
    @EffectFn
    func shout() -> Effect<String, Never, NoRequirements> {
        let first = #yield(Effect.succeed(exclaim(label)))
        let second = #yield(Effect.succeed(exclaim(label)))
        return first + second
    }
}

private actor Store {
    let name = "store"

    @EffectFn
    func describe() -> Effect<String, Never, NoRequirements> {
        let prefix = #yield(Effect.succeed(name))
        return prefix + ":" + name
    }
}

private struct Counter {
    var count = 1

    @EffectFn
    mutating func snapshot() -> Effect<Int, Never, NoRequirements> {
        let value = #yield(Effect.succeed(count))
        return value + count
    }
}
