import CoreEffect

/// How many effects a combinator such as ``Effect/all(_:concurrency:)`` runs at once.
public enum Concurrency: Sendable, Equatable {
    /// One at a time, on the running fiber.
    case sequential
    /// At most this many at once, each on a fiber of its own.
    case bounded(Int)
    /// All at once, each on a fiber of its own.
    case unbounded
    /// The concurrency of the ``References/CurrentConcurrency`` reference.
    case inherit

    var raw: CoreEffect.Concurrency {
        switch self {
        case .sequential: .sequential
        case .bounded(let limit): .bounded(limit)
        case .unbounded: .unbounded
        case .inherit: .inherit
        }
    }

    init(raw: CoreEffect.Concurrency) {
        switch raw {
        case .sequential: self = .sequential
        case .bounded(let limit): self = .bounded(limit)
        case .unbounded: self = .unbounded
        case .inherit: self = .inherit
        }
    }
}

/// How a forked fiber starts.
public struct ForkOptions: Sendable, Equatable {
    /// Whether the child runs on the forking fiber's thread until it first suspends, before the
    /// fork returns.
    public var startsImmediately: Bool
    /// The interruptibility the child starts with.
    public var interruptibility: ForkInterruptibility

    /// Creates fork options; by default, as in Effect, the child starts on its own task and is
    /// interruptible.
    public init(
        startsImmediately: Bool = false,
        interruptibility: ForkInterruptibility = .interruptible
    ) {
        self.startsImmediately = startsImmediately
        self.interruptibility = interruptibility
    }

    var raw: CoreEffect.ForkOptions {
        CoreEffect.ForkOptions(
            startsImmediately: startsImmediately,
            interruptibility: interruptibility.raw
        )
    }
}

/// The interruptibility a forked fiber starts with.
public enum ForkInterruptibility: Sendable, Equatable {
    /// The forking fiber's interruptibility where it forks.
    case inherit
    /// Interruptible.
    case interruptible
    /// Uninterruptible.
    case uninterruptible

    var raw: CoreEffect.ForkInterruptibility {
        switch self {
        case .inherit: .inherit
        case .interruptible: .interruptible
        case .uninterruptible: .uninterruptible
        }
    }
}
