import CoreEffect
import Testing

/// A fiber forked into a scope that closes while the fiber starts is interrupted, as Effect's
/// `forkIn` does when it finds the scope closed after starting the child.
@Suite("fork(in:) into a closing scope")
struct ForkInClosingScopeTests {
    @Test("a child that closes its scope while it starts is interrupted")
    func childClosingItsScopeIsInterrupted() async throws {
        let executor = ManualExecutor()
        let scope = Scope()
        let child = scope.close(.void).andThen(.never)
        let parent = Effect.runFork(
            child.fork(in: scope, options: ForkOptions(startsImmediately: true)),
            executor: executor
        )
        executor.drain()
        let fiber = try #require(await parent.awaitExit().result.get() as? Fiber)
        #expect(fiber.poll()?.hasInterrupts == true)
    }
}
