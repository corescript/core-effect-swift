extension Scope {
    /// An effect that closes the scope with `exit`, running its finalizers uninterruptibly.
    ///
    /// Every finalizer runs even if some fail, and the effect fails with their causes combined
    /// into one flat cause. Closing a closed scope does nothing.
    public func close(_ exit: Exit) -> Effect {
        Effect.suspend {
            guard let entries = self.takeFinalizersForClose(exit), !entries.isEmpty else {
                return .void
            }
            return self.run(entries, exit)
        }
        .uninterruptible
    }

    private func run(_ entries: [Entry], _ exit: Exit) -> Effect {
        if entries.count == 1 { return Scope.run(entries[0], exit) }
        switch strategy {
        case .sequential:
            return Scope.collect(entries.map { Scope.run($0, exit).exit }, .sequential)
        case .parallel:
            return parallel(entries, exit, .unbounded)
        case .parallelN(let limit):
            return parallel(entries, exit, .bounded(limit))
        }
    }

    /// Runs the finalizers on fibers of their own, skipping the `fork(in:)` finalizer of the
    /// closing fiber itself, which would otherwise wait for the closing fiber to finish.
    private func parallel(_ entries: [Entry], _ exit: Exit, _ concurrency: Concurrency) -> Effect {
        .withFiber { closing in
            let runnable = entries.filter { $0.owner !== closing }
            return Scope.collect(runnable.map { Scope.run($0, exit).exit }, concurrency)
        }
    }

    private static func run(_ entry: Entry, _ exit: Exit) -> Effect {
        .suspend { try entry.finalizer(exit) }
    }

    private static func collect(_ finalizers: [Effect], _ concurrency: Concurrency) -> Effect {
        Effect.all(finalizers, concurrency: concurrency).flatMap { exits in
            let exits = (exits as? [Any] ?? []).compactMap { $0 as? Exit }
            return Effect(exit: Exit.asVoidAll(exits))
        }
    }
}
