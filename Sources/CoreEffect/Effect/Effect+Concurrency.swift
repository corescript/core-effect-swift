/// How many effects a combinator such as ``Effect/all(_:concurrency:mode:)`` runs at once.
public enum Concurrency: Sendable, Equatable {
    /// One at a time, on the running fiber.
    case sequential
    /// At most this many at once, each on a fiber of its own; 1 or less runs one at a time.
    case bounded(Int)
    /// All at once, each on a fiber of its own.
    case unbounded
    /// The concurrency in the ``References/currentConcurrency`` reference.
    case inherit

    /// The most effects to run at once in `context`, or `nil` for no limit.
    func limit(in context: Context) -> Int? {
        switch self {
        case .sequential: 1
        case .bounded(let limit): max(1, limit)
        case .unbounded: nil
        case .inherit:
            switch context[References.currentConcurrency] as? Concurrency {
            case nil, .inherit?: nil
            case let inherited?: inherited.limit(in: context)
            }
        }
    }
}

extension Effect {
    /// What ``all(_:concurrency:mode:)`` succeeds with.
    public enum AllMode: Sendable, Equatable {
        /// The values, in input order; the first typed failure fails the whole.
        case `default`
        /// One ``Exit`` per effect, in input order: a success, or a failure holding one typed
        /// error. Defects and interruptions still fail the whole.
        case result
        /// The values, when every effect succeeds; otherwise every effect still runs and the
        /// whole fails with an `[Any?]` holding each typed error, `nil` for each success.
        case validate
    }

    /// Runs `effects` and succeeds with their outcomes, as `[Any]` in input order.
    ///
    /// Run concurrently, the first failure interrupts the effects still running, and the whole
    /// fails with the causes of every effect that failed other than by that interruption.
    public static func all(
        _ effects: [Effect],
        concurrency: Concurrency = .sequential,
        mode: AllMode = .default
    ) -> Effect {
        switch mode {
        case .default:
            return run(effects.count, concurrency, discard: false) { effects[$0] }
        case .result:
            return run(effects.count, concurrency, discard: false) { effects[$0].captured }
        case .validate:
            return run(effects.count, concurrency, discard: false) { effects[$0].captured }
                .flatMap(validated)
        }
    }

    /// Runs the effect `body` builds for each item and its index, and succeeds with their values
    /// as `[Any]` in input order.
    public static func forEach(
        _ items: [Any],
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Any, Int) throws -> Effect
    ) -> Effect {
        let items = items.map(Box.init)
        return run(items.count, concurrency, discard: false) { try body(items[$0].value, $0) }
    }

    /// Runs the effect `body` builds for each item and its index, and succeeds with `()`.
    public static func forEachDiscarding(
        _ items: [Any],
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Any, Int) throws -> Effect
    ) -> Effect {
        let items = items.map(Box.init)
        return run(items.count, concurrency, discard: true) { try body(items[$0].value, $0) }
    }

    /// Runs the effect `body` builds for each item and its index, separating successes from
    /// typed failures.
    ///
    /// Succeeds with the tuple `([Any], [Any])` of the values of those that succeeded and the
    /// typed errors of those that failed, each in input order. Defects and interruptions still
    /// fail the whole.
    public static func partition(
        _ items: [Any],
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Any, Int) throws -> Effect
    ) -> Effect {
        let items = items.map(Box.init)
        return run(items.count, concurrency, discard: false) {
            try body(items[$0].value, $0).captured
        }
        .map { exits in
            var passes: [Any] = []
            var fails: [Any] = []
            for case let exit as Exit in exits as? [Any] ?? [] {
                switch exit {
                case .success(let value): passes.append(value.value)
                case .failure(let cause): fails.append(contentsOf: cause.failures.prefix(1))
                }
            }
            return (passes, fails)
        }
    }

    /// Succeeds with `Exit.success` or `Exit.fail` of the first typed failure; defects and
    /// interruptions fail as they are.
    var captured: Effect {
        foldCause(
            onFailure: { cause in
                switch cause.recovery {
                case .recover(let error): .succeed(Exit.fail(error.value))
                case .propagate(let cause): .failCause(cause)
                }
            },
            onSuccess: { .succeed(Exit.succeed($0)) }
        )
    }

    private static func validated(_ exits: Any) -> Effect {
        let exits = (exits as? [Any] ?? []).compactMap { $0 as? Exit }
        guard exits.contains(where: \.isFailure) else {
            return .succeed(exits.compactMap { try? $0.result.get() })
        }
        return .fail(exits.map { $0.cause?.firstError })
    }

    /// Runs `count` effects that `make` builds by index, with `concurrency`.
    static func run(
        _ count: Int,
        _ concurrency: Concurrency,
        discard: Bool,
        _ make: @escaping @Sendable (Int) throws -> Effect
    ) -> Effect {
        Effect(
            .withLoop { loop in
                let limit = concurrency.limit(in: loop.context) ?? .max
                guard limit > 1, count > 0 else {
                    return .gen { SequentialRun(count: count, discard: discard, make: make) }
                }
                return ConcurrentRun.effect(
                    count: count,
                    limit: limit,
                    discard: discard,
                    make: make
                )
            }
        )
    }
}
