// Measures CS-0001's gate-5 baselines. Run in release: `mise run bench`.

let runs = 5
let cases: [Benchmark] = [
    LoopCases.generator,
    EffectBlockCases.loop,
    LoopCases.flatMapChain,
    LoopCases.asyncAwait,
    ForkCases.cooperativePool,
    ForkCases.fifoExecutor,
]

print("| Case | Steps | Median total | Per step |")
print("| --- | ---: | ---: | ---: |")
for benchmark in cases {
    let median = try await benchmark.median(runs: runs)
    let total = median.nanoseconds / 1e6
    let perStep = median.nanoseconds / Double(benchmark.steps)
    let row = [
        benchmark.name,
        "\(benchmark.steps)",
        "\(Int(total.rounded())) ms",
        "\((perStep * 10).rounded() / 10) ns",
    ]
    print("| " + row.joined(separator: " | ") + " |")
}
