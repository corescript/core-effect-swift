import Effect

/// The pure loop of ``LoopCases`` as an `#effect` block, which the macro lowers to a chain of
/// continuations.
enum EffectBlockCases {
    static let loop = Benchmark(name: "#effect block continuations", steps: LoopCases.steps) {
        let count = try await Effect.run(countingBlock(to: LoopCases.steps))
        precondition(count == LoopCases.steps)
    }

    private static func countingBlock(to limit: Int) -> Effect<Int, Never, NoRequirements> {
        #effect {
            var count = 0
            for _ in 0..<limit {
                count = #yield(Effect.succeed(count + 1))
            }
            return count
        }
    }
}
