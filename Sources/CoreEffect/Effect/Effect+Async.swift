extension Effect {
    /// An effect that suspends the fiber until `register` resumes it.
    ///
    /// `register` runs when the effect runs and receives `resume`, which continues the fiber
    /// with the given effect; only the first call counts, and it may come at once or from any
    /// thread later. `register` may return a canceller effect, which runs if the fiber is
    /// interrupted while it waits.
    public static func callback(
        _ register:
            @escaping @Sendable (_ resume: @escaping @Sendable (Effect) -> Void) throws
            -> Effect?
    ) -> Effect {
        Effect(.callback(register))
    }

    /// An effect that runs a Swift `async` function and succeeds with its result, or fails with
    /// the error it throws as a typed failure.
    ///
    /// The function runs in a new Swift task that prefers the fiber's executor. Interrupting the
    /// fiber cancels that task and resumes the fiber with the interruption at once, without
    /// waiting for the task to observe the cancellation; the fiber's own task is never cancelled.
    public static func async(_ body: @escaping @Sendable () async throws -> Any) -> Effect {
        Effect(
            .withLoop { loop in
                let executor = loop.executor
                return .callback { resume in
                    let task = Task(executorPreference: executor) {
                        do {
                            resume(.succeed(try await body()))
                        } catch {
                            resume(.fail(error))
                        }
                    }
                    return .sync { task.cancel() }
                }
            }
        )
    }
}
