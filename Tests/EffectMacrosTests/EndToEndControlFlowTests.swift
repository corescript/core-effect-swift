import Effect
import Testing

private func classify(_ value: Int, _ log: EventLog) -> Effect<String, Never, NoRequirements> {
    #effect {
        var label = "none"
        if #yield(log.step("check", value)) > 10 {
            label = "big"
            _ = #yield(log.step("big", 0))
        } else if value > 0 {
            label = "small"
        } else {
            return "negative"
        }
        if value == 5 {
            return "five"
        }
        label += "!"
        return label
    }
}

private func conditions(_ input: Int?, _ log: EventLog) -> Effect<Int, Never, NoRequirements> {
    #effect {
        if let value = input, value > #yield(log.step("limit", 2)), #yield(log.step("flag", 1)) == 1
        {
            return value
        } else if input == nil {
            return -1
        }
        guard let value = input, value != #yield(log.step("forbidden", 2)) else {
            return -3
        }
        return 0 - value
    }
}

private func classifySwitch(_ value: Int, _ log: EventLog) -> Effect<String, Never, NoRequirements>
{
    #effect {
        var result = ""
        switch #yield(log.step("subject", value)) {
        case 0:
            result = "zero"
        case let number where number < 0:
            return "negative"
        case 1, 2:
            result = "few"
            if value == 2 {
                break
            }
            result += "+"
        default:
            result = "many"
            _ = #yield(log.step("many", value))
        }
        return result + "."
    }
}

private func implicitIf(_ flag: Bool, _ log: EventLog) -> Effect<Int, Never, NoRequirements> {
    #effect {
        if flag { #yield(log.step("yes", 1)) } else { 2 }
    }
}

private func loops(_ log: EventLog) -> Effect<[Int], Never, NoRequirements> {
    #effect {
        var seen: [Int] = []
        outer: for i in 0..<5 where i != 1 {
            for j in 0..<3 {
                if j == 2 { continue outer }
                if i == 4 { break outer }
                seen.append(#yield(log.step("pair", i * 10 + j)))
            }
        }
        var countdown = 3
        while countdown > #yield(log.step("floor", 0)) {
            countdown -= 1
            if countdown == 1 { continue }
            seen.append(countdown)
        }
        var tries = 0
        repeat {
            tries += 1
            if tries == 2 { continue }
            seen.append(#yield(log.step("try", 100 + tries)))
        } while tries < 3
        for case let value? in [1, nil, 3] as [Int?] {
            seen.append(#yield(log.step("some", value)))
        }
        for var value in [7] {
            value += #yield(log.step("seven", 1))
            seen.append(value)
        }
        return seen
    }
}

private func earlyReturn(_ log: EventLog) -> Effect<Int, Never, NoRequirements> {
    #effect {
        for i in 0..<10 {
            if #yield(log.step("probe", i)) == 3 {
                return i * 100
            }
        }
        return -1
    }
}

private func errors(_ mode: Int, _ log: EventLog) -> Effect<String, any Error, NoRequirements> {
    #effect {
        var trace = ""
        do {
            trace += "a"
            if mode == 1 { throw StoreError.offline }
            let value: Int = #yield(
                mode == 2
                    ? Effect<Int, StoreError, NoRequirements>.fail(.offline)
                    : log.step("ok", 1).widenFailure()
            )
            trace += "\(value)"
            if mode == 3 { return "early" }
        } catch StoreError.offline {
            trace += "offline"
        } catch {
            trace += "other"
        }
        do throws(LoadCartError) {
            if mode == 4 { throw LoadCartError.notFound(id: "x") }
        } catch .notFound(let id) {
            trace += "missing \(id)"
        } catch {
            throw error
        }
        return trace
    }
}

private func deferred(_ fail: Bool, _ log: EventLog) -> Effect<Int, StoreError, NoRequirements> {
    #effect {
        defer { log.append("first defer") }
        defer {
            log.append("second defer")
            _ = #yield(log.step("cleanup", 0))
        }
        log.append("body")
        if fail {
            _ = #yield(Effect<Int, StoreError, NoRequirements>.fail(.offline))
        }
        return 1
    }
}

private func deferredInit(_ flag: Bool, _ log: EventLog) -> Effect<Int, Never, NoRequirements> {
    #effect {
        let value: Int
        if flag {
            value = #yield(log.step("then", 1))
        } else {
            value = 2
        }
        return #yield(log.step("after", value))
    }
}

private func optionalSuccess(_ log: EventLog) -> Effect<Int?, Never, NoRequirements> {
    #effect {
        for i in 0..<3 {
            do {
                if #yield(log.step("opt", i)) == 1 { return nil }
            }
        }
        return 5
    }
}

private func labeledDo(_ log: EventLog) -> Effect<Int, any Error, NoRequirements> {
    #effect {
        var result = 0
        work: do {
            result = #yield(log.step("work", 1))
            if result == 1 { break work }
            result = 99
        } catch {
            result = -1
        }
        return result
    }
}

/// CS-0001 gate 3, second bullet: `guard`, `if`/`else` with and without a join continuation,
/// `switch`, `for`/`while`/`repeat`-`while` with `break`/`continue`/`return`, `do`/`catch`,
/// `defer`, and a `var` mutated across `#yield`, compiled and run.
@Suite("End to end: control flow")
struct EndToEndControlFlowTests {
    @Test("if/else with and without a join continuation, and a var across #yield")
    func ifElse() async throws {
        let log = EventLog()
        #expect(try await Effect.run(classify(20, log)) == "big!")
        #expect(log.entries == ["check", "big"])
        #expect(try await Effect.run(classify(3, log)) == "small!")
        #expect(try await Effect.run(classify(5, log)) == "five")
        #expect(try await Effect.run(classify(-1, log)) == "negative")
        #expect(try await Effect.run(implicitIf(true, log)) == 1)
        #expect(try await Effect.run(implicitIf(false, log)) == 2)
    }

    @Test("if and guard conditions yield in order and short-circuit")
    func conditionsAndGuard() async throws {
        let log = EventLog()
        #expect(try await Effect.run(conditions(5, log)) == 5)
        #expect(log.entries == ["limit", "flag"])
        let skipped = EventLog()
        #expect(try await Effect.run(conditions(1, skipped)) == -1)
        #expect(skipped.entries == ["limit", "forbidden"])
        #expect(try await Effect.run(conditions(nil, log)) == -1)
        #expect(try await Effect.run(conditions(2, log)) == -3)
    }

    @Test("switch joins after its cases, and break continues after it")
    func switchStatement() async throws {
        let log = EventLog()
        #expect(try await Effect.run(classifySwitch(0, log)) == "zero.")
        #expect(try await Effect.run(classifySwitch(-4, log)) == "negative")
        #expect(try await Effect.run(classifySwitch(1, log)) == "few+.")
        #expect(try await Effect.run(classifySwitch(2, log)) == "few.")
        #expect(try await Effect.run(classifySwitch(9, log)) == "many.")
    }

    @Test("for, while and repeat-while with break, continue, labels and patterns")
    func loopsRun() async throws {
        let seen = try await Effect.run(loops(EventLog()))
        #expect(seen == [0, 1, 20, 21, 30, 31, 2, 0, 101, 103, 1, 3, 8])
        #expect(try await Effect.run(earlyReturn(EventLog())) == 300)
    }

    @Test("do/catch, catch patterns and do throws(E)")
    func doCatch() async throws {
        let log = EventLog()
        #expect(try await Effect.run(errors(0, log)) == "a1")
        #expect(try await Effect.run(errors(1, log)) == "aoffline")
        #expect(try await Effect.run(errors(2, log)) == "aoffline")
        #expect(try await Effect.run(errors(3, log)) == "early")
        #expect(try await Effect.run(errors(4, log)) == "a1missing x")
        #expect(try await Effect.run(labeledDo(log)) == 1)
    }

    @Test("defer runs in reverse order on success and on failure, and may yield")
    func deferStatements() async throws {
        let success = EventLog()
        #expect(try await Effect.run(deferred(false, success)) == 1)
        #expect(success.entries == ["body", "second defer", "cleanup", "first defer"])
        let failure = EventLog()
        #expect(await Effect.runExit(deferred(true, failure)).cause?.firstError == .offline)
        #expect(failure.entries == ["body", "second defer", "cleanup", "first defer"])
    }

    @Test("a let initialized in branches, and a return of nil from a region")
    func deferredInitialization() async throws {
        let log = EventLog()
        #expect(try await Effect.run(deferredInit(true, log)) == 1)
        #expect(try await Effect.run(deferredInit(false, log)) == 2)
        #expect(try await Effect.run(optionalSuccess(log)) == nil)
    }

    @Test("defer runs when the block is interrupted")
    func deferOnInterruption() async throws {
        let log = EventLog()
        let started = Deferred<Void, Never>()
        let block = #effect {
            defer { log.append("deferred") }
            _ = #yield(started.succeed(()))
            #yield(Effect<Void, Never, NoRequirements>.never)
        }
        let fiber = Effect.fork(block)
        _ = try await Effect.run(started.awaitValue)
        _ = try await Effect.run(fiber.interrupt)
        #expect(log.entries == ["deferred"])
    }

    @Test("loops are stack-safe for 100,000 iterations")
    func stackSafeLoops() async throws {
        let count = 100_000
        let forLoop = #effect {
            var total = 0
            for i in 0..<count {
                total += #yield(Effect.succeed(i % 2))
            }
            return total
        }
        let whileLoop = #effect {
            var remaining = count
            while remaining > 0 {
                remaining -= #yield(Effect.succeed(1))
            }
            return remaining
        }
        let repeatLoop = #effect {
            var iterations = 0
            repeat {
                iterations += #yield(Effect.succeed(1))
            } while iterations < count
            return iterations
        }
        #expect(try await Effect.run(forLoop) == count / 2)
        #expect(try await Effect.run(whileLoop) == 0)
        #expect(try await Effect.run(repeatLoop) == count)
    }
}
