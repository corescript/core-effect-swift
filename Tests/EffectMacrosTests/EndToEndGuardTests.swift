import Effect
import Testing

/// `#yield` in the `where` clause of a `switch` case or a `catch` clause, compared with the same
/// code in plain Swift, where the effect is a synchronous call.
@Suite("End to end: case and catch guards")
struct EndToEndGuardTests {
    @Test(
        "A case guard with #yield runs only when its pattern matches, and cases match in order",
        arguments: [GuardKind.a(3), .a(4), .a(9), .a(1), .b, .c]
    )
    func switchGuard(kind: GuardKind) async throws {
        let log = EventLog()
        let effect: Effect<Int, Never, NoRequirements> = #effect {
            switch record(log, "subject", kind) {
            case .b:
                return 1
            case .a(let n) where n > 5:
                return 2
            case .a(let n) where #yield(Effect.sync { record(log, "three", n == 3) }):
                return 30 + n
            case .a(let n) where #yield(Effect.sync { record(log, "four", n == 4) }):
                return 40 + n
            case .a:
                return 3
            case .c:
                return 4
            }
        }
        let result = try await Effect.run(effect)
        let plainLog = EventLog()
        #expect(result == plainSwitchGuard(kind, plainLog))
        #expect(log.entries == plainLog.entries)
    }

    @Test(
        "A catch guard with #yield runs only for the errors its pattern matches",
        arguments: [(GuardError.nope, true), (.nope, false), (.other, true)]
    )
    func catchGuard(thrown: GuardError, flag: Bool) async throws {
        let log = EventLog()
        let effect: Effect<Int, GuardError, NoRequirements> = #effect {
            do throws(GuardError) {
                throw thrown
            } catch GuardError.nope where #yield(Effect.sync { record(log, "guard", flag) }) {
                return 10
            } catch {
                return 0
            }
        }
        let result = try await Effect.run(effect)
        let plainLog = EventLog()
        #expect(result == plainCatchGuard(thrown, flag, plainLog))
        #expect(log.entries == plainLog.entries)
    }
}

enum GuardKind: Sendable, CustomTestStringConvertible {
    case a(Int)
    case b
    case c

    var testDescription: String {
        switch self {
        case .a(let n): "a(\(n))"
        case .b: "b"
        case .c: "c"
        }
    }
}

enum GuardError: Error, Equatable {
    case nope
    case other
}

/// `value`, after appending `name` to `log`.
private func record<Value>(_ log: EventLog, _ name: String, _ value: Value) -> Value {
    log.append(name)
    return value
}

private func plainSwitchGuard(_ kind: GuardKind, _ log: EventLog) -> Int {
    switch record(log, "subject", kind) {
    case .b:
        return 1
    case .a(let n) where n > 5:
        return 2
    case .a(let n) where record(log, "three", n == 3):
        return 30 + n
    case .a(let n) where record(log, "four", n == 4):
        return 40 + n
    case .a:
        return 3
    case .c:
        return 4
    }
}

private func plainCatchGuard(_ thrown: GuardError, _ flag: Bool, _ log: EventLog) -> Int {
    do throws(GuardError) {
        throw thrown
    } catch GuardError.nope where record(log, "guard", flag) {
        return 10
    } catch {
        return 0
    }
}
