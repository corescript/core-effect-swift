/// One measured case: runs `body` several times and reports the median.
struct Benchmark: Sendable {
    let name: String
    let steps: Int
    let body: @Sendable () async throws -> Void

    /// The median of `runs` timed runs, after one untimed warm-up run.
    func median(runs: Int) async throws -> Duration {
        try await body()
        var samples: [Duration] = []
        for _ in 0..<runs {
            let clock = ContinuousClock()
            let start = clock.now
            try await body()
            samples.append(clock.now - start)
        }
        return samples.sorted()[runs / 2]
    }
}

extension Duration {
    /// The duration in nanoseconds, as a floating-point number.
    var nanoseconds: Double {
        Double(components.seconds) * 1e9 + Double(components.attoseconds) / 1e9
    }
}
