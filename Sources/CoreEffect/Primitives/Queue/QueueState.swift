/// A queue's state machine, free of waiting: every operation runs under the queue's lock and
/// leaves the resumptions it decides in `wakeups`.
///
/// Items handed to a waiting taker leave the buffer at once but stay `granted`, still counted
/// against the capacity, until the taker consumes them in the step it resumes in; a taker
/// interrupted before that gives them back to the front of the buffer.
struct QueueState {
    enum Status {
        case open
        /// Ended: no new offers; takers drain the buffer and the waiting offers.
        case closing(Cause)
        /// Drained or shut down: every take fails with the cause.
        case done(Cause)
    }

    struct TakeRequest {
        let min: Int
        let max: Int
        /// Whether the taker receives an array rather than one item.
        let batch: Bool
    }

    struct PendingOffer {
        var items: [Box]
        var offset = 0
        let batch: Bool
    }

    struct Grant {
        let items: [Box]
        let batch: Bool
    }

    enum Offered {
        case accepted
        case rejected
        /// A suspending queue that is open and full.
        case full
    }

    let capacity: Int
    let strategy: Queue.Strategy
    var status = Status.open
    var items = FIFOBuffer<Box>()
    var granted: [Int: Grant] = [:]
    var grantedCount = 0
    var takers = WaitQueue<TakeRequest>()
    var peekers = WaitQueue<Void>()
    var offers = WaitQueue<PendingOffer>()
    var awaiters = WaitQueue<Void>()
    var wakeups = Wakeups()

    init(capacity: Int, strategy: Queue.Strategy) {
        self.capacity = capacity
        self.strategy = strategy
    }

    var isOpen: Bool {
        if case .open = status { true } else { false }
    }

    var doneCause: Cause? {
        if case .done(let cause) = status { cause } else { nil }
    }

    /// The items buffered or on their way to a taker; none once the queue is done.
    var size: Int {
        doneCause == nil ? items.count + grantedCount : 0
    }

    private var hasRoom: Bool { items.count + grantedCount < capacity }

    /// How many more items fit: for a queue without capacity, one per waiting taker.
    private var room: Int {
        capacity == 0 ? takers.count - items.count : capacity - items.count - grantedCount
    }

    /// How many items a taker asking for at least `min` waits for while the queue is open.
    func need(_ min: Int) -> Int {
        Swift.min(min, Swift.max(capacity, 1))
    }

    mutating func offer(_ item: Box) -> Offered {
        guard isOpen else { return .rejected }
        if hasRoom || (capacity == 0 && !takers.isEmpty) {
            items.append(item)
            serveTakers()
            return .accepted
        }
        switch strategy {
        case .suspend: return .full
        case .dropping: return .rejected
        case .sliding:
            // With every buffered item already on its way to a taker, the newest item is the one
            // that slides out.
            guard capacity > 0, items.removeFirst() != nil else { return .accepted }
            items.append(item)
            return .accepted
        }
    }

    /// Buffers what fits of `offered` and returns the items rejected and, for a suspending
    /// queue, the items still waiting for room.
    mutating func offerAll(_ offered: [Box]) -> (rejected: [Box], waiting: [Box]) {
        guard isOpen else { return (offered, []) }
        if capacity == .max || strategy == .sliding {
            items.append(contentsOf: offered)
            if strategy == .sliding { _ = items.removeFirst(Swift.max(0, -room)) }
            serveTakers()
            return ([], [])
        }
        let free = Swift.max(0, Swift.min(offered.count, room))
        items.append(contentsOf: offered[..<free])
        serveTakers()
        let rest = Array(offered[free...])
        return strategy == .suspend ? ([], rest) : (rest, [])
    }

    /// Moves waiting offers' items into the room takes have made, oldest first.
    mutating func admitOffers() {
        while hasRoom, let item = takeOfferItem() {
            items.append(item)
        }
    }

    /// Takes the next item of the oldest waiting offer, settling the offer once all of its items
    /// are taken; `nil` when no offer waits.
    ///
    /// An offer an interruption has ended is dropped instead: its fiber withdraws it. The offer's
    /// last item claims the wait first, so a settled offer reaches its fiber even if the fiber is
    /// interrupted meanwhile: an interrupted offer never enqueues its item.
    mutating func takeOfferItem() -> Box? {
        while let offer = offers.waiters.first {
            let isLast = offer.request.offset + 1 == offer.request.items.count
            guard isLast ? offer.claim() : offer.isWaiting else {
                offers.waiters.removeFirst()
                continue
            }
            offers.waiters[0].request.offset += 1
            if isLast {
                offers.waiters.removeFirst()
                wakeups.resume(offer.resume, with: .succeed(offer.request.batch ? [Any]() : true))
            }
            return offer.request.items[offer.request.offset]
        }
        return nil
    }

    mutating func cancelOffer(_ id: Int) {
        guard offers.remove(id) != nil else { return }
        settle()
    }

    /// Ends an open queue with `cause`; returns whether it was open.
    mutating func end(_ cause: Cause) -> Bool {
        guard isOpen else { return false }
        status = .closing(cause)
        serveTakers()
        settle()
        return true
    }

    /// Ends the queue at once: discards its items, rejects waiting offers and fails every waiter,
    /// with the ending cause if the queue was ending, otherwise with interruption.
    mutating func shutdown() -> Bool {
        let cause: Cause
        switch status {
        case .done: return false
        case .open: cause = .interruption(fiberID: nil)
        case .closing(let ending): cause = ending
        }
        _ = items.removeAll()
        for offer in offers.removeAll() {
            let rest = offer.request.items[offer.request.offset...].map(\.value)
            wakeups.resume(offer.resume, with: .succeed(offer.request.batch ? rest : false))
        }
        finish(cause)
        return true
    }

    /// Finishes an ending queue once nothing is left to take.
    mutating func settle() {
        guard case .closing(let cause) = status, items.isEmpty, offers.isEmpty, granted.isEmpty
        else { return }
        finish(cause)
    }

    private mutating func finish(_ cause: Cause) {
        status = .done(cause)
        for taker in takers.removeAll() {
            wakeups.resume(taker.resume, with: .failCause(cause))
        }
        for peeker in peekers.removeAll() {
            wakeups.resume(peeker.resume, with: .failCause(cause))
        }
        for awaiter in awaiters.removeAll() {
            wakeups.resume(awaiter.resume, with: Queue.termination(cause))
        }
    }
}
