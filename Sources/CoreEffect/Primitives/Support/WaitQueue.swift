/// The fibers waiting on a primitive, oldest first, each with what it asks for.
///
/// It lives in the primitive's locked state, so that lock alone guards it.
struct WaitQueue<Request> {
    struct Waiter {
        let id: Int
        var request: Request
        let resume: @Sendable (Effect) -> Void
        /// The wait itself, when the primitive claims it before acting on it.
        let waker: Waker?

        /// Whether the fiber still waits: no interruption has ended its wait.
        var isWaiting: Bool { waker?.isWaiting ?? true }

        /// Claims the wait, so that only the primitive ends it; `false` when an interruption
        /// has already ended it.
        func claim() -> Bool {
            waker?.claim() ?? true
        }
    }

    var waiters: [Waiter] = []
    private var nextID = 0

    var isEmpty: Bool { waiters.isEmpty }
    var count: Int { waiters.count }

    /// Adds a waiter at the back and returns its ID, unique within this queue.
    mutating func append(_ request: Request, _ resume: @escaping @Sendable (Effect) -> Void) -> Int
    {
        defer { nextID += 1 }
        waiters.append(Waiter(id: nextID, request: request, resume: resume, waker: nil))
        return nextID
    }

    /// Adds a waiter whose wait the primitive may claim at the back and returns its ID.
    mutating func append(_ request: Request, _ waker: Waker) -> Int {
        defer { nextID += 1 }
        let resume: @Sendable (Effect) -> Void = { waker.resume($0) }
        waiters.append(Waiter(id: nextID, request: request, resume: resume, waker: waker))
        return nextID
    }

    /// Removes the waiter with ID `id`, if it still waits.
    @discardableResult
    mutating func remove(_ id: Int) -> Waiter? {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return nil }
        return waiters.remove(at: index)
    }

    mutating func removeAll() -> [Waiter] {
        defer { waiters = [] }
        return waiters
    }
}

/// The resumptions a primitive decides under its lock, run once the lock is released.
///
/// A resumption either hands the waiter an effect as it is, or hands it the claim it was
/// granted, which the waiter consumes in the step it resumes in.
struct Wakeups {
    private enum Wakeup {
        case effect(@Sendable (Effect) -> Void, Effect)
        case grant(@Sendable (Effect) -> Void, id: Int)
    }

    private var pending: [Wakeup] = []

    mutating func resume(_ resume: @escaping @Sendable (Effect) -> Void, with effect: Effect) {
        pending.append(.effect(resume, effect))
    }

    /// Resumes a waiter to consume the claim it was granted under `id`.
    mutating func grant(_ resume: @escaping @Sendable (Effect) -> Void, id: Int) {
        pending.append(.grant(resume, id: id))
    }

    mutating func take() -> Wakeups {
        defer { pending = [] }
        return self
    }

    /// Runs the resumptions; a granted waiter resumes with the effect `consume` builds for it.
    func run(consume: (Int) -> Effect) {
        for wakeup in pending {
            switch wakeup {
            case .effect(let resume, let effect): resume(effect)
            case .grant(let resume, let id): resume(consume(id))
            }
        }
    }
}

/// How a wait ends when a fiber asks a primitive: at once with an effect, or waiting under an ID.
enum Admission: Sendable {
    case ready(Effect)
    case waiting(Int)
}

extension Effect {
    /// An effect that asks a primitive to admit the fiber.
    ///
    /// `admit` runs under the primitive's lock and either completes at once, with what it claimed
    /// reaching the fiber's continuation in the same step, or registers `resume` and returns the
    /// waiter's ID. If the fiber is interrupted while it waits, `cancel` withdraws that waiter
    /// and gives back anything it was granted but had not yet received.
    static func admission(
        _ admit: @escaping @Sendable (_ resume: @escaping @Sendable (Effect) -> Void) -> Admission,
        cancel: @escaping @Sendable (Int) -> Void
    ) -> Effect {
        .callback { resume in
            switch admit(resume) {
            case .ready(let effect):
                resume(effect)
                return nil
            case .waiting(let id):
                return .sync { cancel(id) }
            }
        }
    }

    /// An effect that asks a primitive to admit the fiber, as ``admission(_:cancel:)`` does, for
    /// a request whose admission the primitive cannot give back, such as an offer.
    ///
    /// `admit` registers the fiber's ``Waker``. Before the primitive acts on a waiting request,
    /// it claims the wait, skipping a waiter an interruption has already ended; a claimed waiter
    /// receives what the primitive resumes it with even if it is interrupted meanwhile.
    static func claimableAdmission(
        _ admit: @escaping @Sendable (_ waker: Waker) -> Admission,
        cancel: @escaping @Sendable (Int) -> Void
    ) -> Effect {
        Effect(
            .claimableCallback { waker in
                switch admit(waker) {
                case .ready(let effect):
                    waker.resume(effect)
                    return nil
                case .waiting(let id):
                    return .sync { cancel(id) }
                }
            }
        )
    }

    /// An effect that runs `body` and continues with the effect it returns in the same step, so
    /// that whatever `body` claims reaches the continuation even if the fiber is interrupted
    /// meanwhile.
    static func claim(_ body: @escaping @Sendable () -> Effect) -> Effect {
        .callback { resume in
            resume(body())
            return nil
        }
    }
}
