import CoreEffect
import Synchronization

/// The fixtures of Effect's `Layer.test.ts`.
enum LayerFixtures {
    /// A count that closures bump as they run.
    final class Counter: Sendable {
        private let count = Mutex(0)

        /// Adds one and returns the new count.
        @discardableResult
        func increment() -> Int {
            count.withLock { count in
                count += 1
                return count
            }
        }

        var value: Int {
            count.withLock { $0 }
        }
    }

    /// Module `number`: a layer providing `Service<number>`, acquired and released in the layer's
    /// scope, that logs `Acquiring Module <number>` and `Releasing Module <number>`.
    static func module(_ number: Int, _ log: Log) -> Layer {
        .effect(
            "Service\(number)",
            .acquireRelease(acquire: log.record(acquiring(number)).as(number)) { _, _ in
                log.record(releasing(number))
            }
        )
    }

    static func acquiring(_ number: Int) -> String {
        "Acquiring Module \(number)"
    }

    static func releasing(_ number: Int) -> String {
        "Releasing Module \(number)"
    }

    /// Builds `layer` in a scope that closes before the effect succeeds with the layer's context.
    static func buildScoped(_ layer: Layer) -> Effect {
        .scoped(Layer.build(layer))
    }

    /// Runs `effect` with every fiber on one FIFO thread, so concurrent fibers interleave in the
    /// order Effect's single-threaded scheduler runs them.
    static func runInOrder(_ effect: Effect) async throws -> Any {
        try await Effect.run(effect, executor: FIFOExecutor(label: "layers"))
    }

    /// A layer providing `Shared`, whose release adds one to `released`.
    static func releaseCounted(_ released: Ref) -> Layer {
        .effect(
            "Shared",
            .acquireRelease(acquire: .succeed(1)) { _, _ in released.update { ($0 as! Int) + 1 } }
        )
    }
}

/// Retries an effect after a typed failure at most `times` times, at once.
struct Recurs: RetryPolicy {
    let times: Int

    func retrying(_ effect: Effect) -> Effect {
        guard times > 0 else { return effect }
        return effect.catch { _ in Recurs(times: times - 1).retrying(effect) }
    }
}
