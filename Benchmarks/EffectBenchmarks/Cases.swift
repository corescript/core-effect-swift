import CoreEffect

/// The pure loops CS-0001's gate 5 compares, each one million steps long.
enum LoopCases {
    static let steps = 1_000_000

    /// `CoreEffect.Generator` state machine driven by `Effect.gen`, as CoreScript compiles a
    /// TypeScript `function*`.
    static let generator = Benchmark(name: "CoreEffect.Generator state machine", steps: steps) {
        let exit = await Effect.runExit(Effect.gen { CountingGenerator(iterations: steps) })
        try check(exit, steps)
    }

    /// The same loop as a chain of erased `flatMap`s built lazily, one step at a time.
    static let flatMapChain = Benchmark(name: "CoreEffect flatMap chain", steps: steps) {
        let exit = await Effect.runExit(count(from: 0, to: steps))
        try check(exit, steps)
    }

    /// The baseline: a Swift `async` function awaited once per step.
    static let asyncAwait = Benchmark(name: "Swift async/await", steps: steps) {
        var count = 0
        for _ in 0..<steps {
            count = await increment(count)
        }
        precondition(count == steps)
    }

    private static func count(from count: Int, to limit: Int) -> Effect {
        guard count < limit else { return .succeed(count) }
        return Effect.succeed(count + 1).flatMap { next in Self.count(from: next as! Int, to: limit)
        }
    }

    @inline(never)
    private static func increment(_ value: Int) async -> Int {
        value + 1
    }
}

/// Forking a fiber and joining it, on Swift's cooperative pool and on a `FIFOExecutor`.
enum ForkCases {
    static let forks = 10_000

    static let cooperativePool = Benchmark(name: "fork + join, cooperative pool", steps: forks) {
        try check(await Effect.runExit(forkJoinLoop), forks)
    }

    static let fifoExecutor = Benchmark(name: "fork + join, FIFOExecutor", steps: forks) {
        let executor = FIFOExecutor(label: "benchmark")
        try check(await Effect.runExit(forkJoinLoop, executor: executor), forks)
    }

    private static let forkJoinLoop = Effect.forEach(Array(0..<forks)) { item, _ in
        Effect.succeed(item).forkChild().flatMap { fiber in (fiber as! Fiber).join }
    }
    .map { ($0 as! [Any]).count }
}

/// `function* () { let count = 0; for (let i = 0; i < n; i++) count = yield* succeed(count + 1);
/// return count }`, as a hand-written state machine.
final class CountingGenerator: Generator {
    private let iterations: Int
    private var index = 0

    init(iterations: Int) {
        self.iterations = iterations
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        let count = value as? Int ?? 0
        guard index < iterations else { return .returned(count) }
        index += 1
        return .yielded(.succeed(count + 1))
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        throw BenchmarkFailure(description: "unexpected throw: \(error)")
    }

    func `return`(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        .returned(value)
    }
}

struct BenchmarkFailure: Error, CustomStringConvertible {
    let description: String
}

func check(_ exit: Exit, _ expected: Int) throws {
    guard case .success(let value) = exit, value.value as? Int == expected else {
        throw BenchmarkFailure(description: "expected \(expected), got \(exit)")
    }
}
