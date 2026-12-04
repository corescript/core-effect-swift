import Effect
import Testing

/// A failure a consumer's background job fails with.
private struct JobError: Error, Equatable {
    let job: String
}

// The typed fiber collections, used as a dependent package uses them: through `import Effect`
// alone.
@Suite("Effect fiber collections as a dependency")
struct FiberCollectionsTests {
    @Test("A scoped FiberMap runs one job per key and reports the first typed failure")
    func fiberMapJobs() async throws {
        let program: Effect<(Int, JobError?), Never, NoRequirements> = #scoped {
            let jobs = #yield(FiberMap<String, Int, JobError>.make())
            let ok = #yield(jobs.run(forKey: "ok", effect: IOEffect<Int, JobError>.succeed(1)))
            let broken = IOEffect<Int, JobError>.fail(JobError(job: "broken"))
            _ = #yield(jobs.run(forKey: "broken", effect: broken))
            let failure = #yield(jobs.join.exit).cause?.firstError
            return (#yield(ok.join.orDie), failure)
        }
        let (value, failure) = try await Effect.run(program)
        #expect(value == 1)
        #expect(failure == JobError(job: "broken"))
    }

    @Test("Closing the scope interrupts what a FiberSet and a FiberHandle still run")
    func closingInterrupts() async throws {
        let program = #scoped {
            let set = #yield(FiberSet<Void, Never>.make())
            let handle = #yield(FiberHandle<Void, Never>.make())
            let background = #yield(set.run(Effect<Void, Never, NoRequirements>.never))
            let current = #yield(handle.run(effect: Effect<Void, Never, NoRequirements>.never))
            return (background, current)
        }
        let (background, current) = try await Effect.run(program)
        #expect(try await Effect.run(background.awaitExit).hasInterrupts)
        #expect(try await Effect.run(current.awaitExit).hasInterrupts)
    }
}
