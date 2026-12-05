/// A pubsub's state machine, free of waiting: every operation runs under the pubsub's lock and
/// leaves the resumptions it decides in `wakeups`.
///
/// Messages are numbered in publish order. Each subscriber reads from its own position, and a
/// message stays buffered, counted against the capacity, until every subscriber that was
/// subscribed when it was published has read it. Waking a waiting taker counts the messages it
/// was woken for as `reserved`, only so that later arrivals wake other takers: every operation
/// that does not wait still reads them. The woken taker reads in the step it resumes in, as a
/// woken taker retries in Effect, and waits again if too few are left; a taker interrupted first
/// leaves them to the next one.
struct PubSubState {
    struct Entry {
        let value: Box
        var unread: Int
    }

    struct Subscriber {
        /// The number of the next message this subscriber reads.
        var next: Int
        /// How many of its unread messages are reserved for woken takers.
        var reserved = 0
    }

    struct TakeRequest {
        let subscriber: Int
        let min: Int
        let max: Int
        let batch: Bool
    }

    struct Reservation {
        let count: Int
        let request: TakeRequest
    }

    /// What a woken taker does as it resumes.
    enum Resumption: Sendable {
        /// End the take with this effect: the messages, or an interruption.
        case finish(Effect)
        /// Too few messages are left, as an operation that does not wait read some: wait again.
        case wait(TakeRequest)
    }

    enum Published {
        case accepted
        case rejected
        /// A suspending pubsub that is full.
        case full
    }

    let capacity: Int
    let strategy: Queue.Strategy
    var isShutdown = false
    var messages = FIFOBuffer<Entry>()
    /// The number of the oldest buffered message.
    var head = 0
    var subscribers: [Int: Subscriber] = [:]
    var nextSubscriberID = 0
    var takers = WaitQueue<TakeRequest>()
    /// Suspended publishers, each with its items not yet published.
    var publishers = WaitQueue<FIFOBuffer<Box>>()
    var reservations: [Int: Reservation] = [:]
    var wakeups = Wakeups()

    init(capacity: Int, strategy: Queue.Strategy) {
        self.capacity = capacity
        self.strategy = strategy
    }

    private var tail: Int { head + messages.count }

    /// The number of messages buffered; none once the pubsub is shut down.
    var size: Int { isShutdown ? 0 : messages.count }

    // MARK: Publishing

    mutating func publish(_ item: Box) -> Published {
        guard !isShutdown else { return .rejected }
        guard !subscribers.isEmpty else { return .accepted }
        if messages.count >= capacity {
            switch strategy {
            case .suspend: return .full
            case .dropping: return .rejected
            case .sliding: dropOldest()
            }
        }
        append(item)
        settle()
        return .accepted
    }

    /// Publishes what fits of `items` and returns whether all were published and, for a
    /// suspending pubsub, the items still waiting for room.
    mutating func publishAll(_ items: [Box]) -> (published: Bool, waiting: [Box]) {
        guard !isShutdown else { return (false, []) }
        guard !subscribers.isEmpty else { return (true, []) }
        var index = 0
        while index < items.count, messages.count < capacity || strategy == .sliding {
            if messages.count >= capacity { dropOldest() }
            append(items[index])
            index += 1
        }
        settle()
        let rest = Array(items[index...])
        if rest.isEmpty { return (true, []) }
        return (false, strategy == .suspend ? rest : [])
    }

    private mutating func append(_ item: Box) {
        messages.append(Entry(value: item, unread: subscribers.count))
    }

    private mutating func dropOldest() {
        guard messages.removeFirst() != nil else { return }
        head += 1
    }

    /// Moves waiting publishers' items into the buffer while it has room, oldest first; returns
    /// whether it moved any.
    ///
    /// A publisher an interruption has ended is dropped instead: its fiber withdraws it. Its last
    /// item claims the wait first, so an interrupted publisher never publishes that item.
    private mutating func admitPublishers() -> Bool {
        var admitted = false
        while messages.count < capacity, var publisher = publishers.waiters.first {
            let isLast = publisher.request.count <= 1
            guard isLast ? publisher.claim() : publisher.isWaiting else {
                publishers.waiters.removeFirst()
                continue
            }
            if let item = publisher.request.removeFirst() {
                append(item)
                admitted = true
            }
            guard publisher.request.isEmpty else {
                publishers.waiters[0] = publisher
                continue
            }
            publishers.waiters.removeFirst()
            wakeups.resume(publisher.resume, with: .succeed(true))
        }
        return admitted
    }

    // MARK: Subscribing

    /// Adds a subscriber reading from the next message published; returns its ID, which names
    /// no subscriber once the pubsub is shut down.
    mutating func subscribe() -> Int {
        defer { nextSubscriberID += 1 }
        if !isShutdown { subscribers[nextSubscriberID] = Subscriber(next: tail) }
        return nextSubscriberID
    }

    /// Removes a subscriber, interrupting its waiting takers as the fiber with ID `fiberID`, and
    /// frees the messages only it had left to read.
    mutating func unsubscribe(_ id: Int, by fiberID: Int?) {
        guard let subscriber = subscribers.removeValue(forKey: id) else { return }
        for sequence in Swift.max(subscriber.next, head)..<tail {
            messages[sequence - head].unread -= 1
        }
        let waiting = takers.removeAll()
        for taker in waiting where taker.request.subscriber == id {
            wakeups.resume(taker.resume, with: .failCause(.interruption(fiberID: fiberID)))
        }
        takers.waiters = waiting.filter { $0.request.subscriber != id }
        settle()
    }

    /// Shuts the pubsub down and returns whether it was running.
    ///
    /// Every subscriber is removed, and every waiting taker and publisher is interrupted as the
    /// fiber with ID `fiberID`.
    mutating func shutdown(by fiberID: Int?) -> Bool {
        guard !isShutdown else { return false }
        for publisher in publishers.removeAll() {
            wakeups.resume(publisher.resume, with: .failCause(.interruption(fiberID: fiberID)))
        }
        for id in Array(subscribers.keys) { unsubscribe(id, by: fiberID) }
        isShutdown = true
        _ = messages.removeAll()
        return true
    }

    // MARK: Reading

    /// The number of unread messages `subscriber` has left, or `nil` when it is not subscribed.
    func remaining(_ subscriber: Int) -> Int? {
        guard let state = subscribers[subscriber] else { return nil }
        return tail - Swift.max(state.next, head)
    }

    /// The unread messages of `subscriber` that no woken taker counts on.
    private func unreserved(_ subscriber: Int) -> Int? {
        remaining(subscriber).map { $0 - (subscribers[subscriber]?.reserved ?? 0) }
    }

    /// Reads up to `max` messages for `subscriber`, oldest first, and settles the buffer.
    ///
    /// It sees every unread message: a woken taker that finds too few left when it resumes waits
    /// again, as in Effect.
    mutating func take(_ subscriber: Int, max: Int) -> [Box] {
        defer { settle() }
        let taken = read(subscriber, max: max)
        shrinkReservations(of: subscriber)
        return taken
    }

    /// Lowers what the woken takers of `subscriber` expect to its unread messages, once an
    /// operation that does not wait read some of them, so the next wake-up counts only messages
    /// that are left.
    private mutating func shrinkReservations(of subscriber: Int) {
        guard var excess = unreserved(subscriber).map({ -$0 }), excess > 0 else { return }
        for (id, reservation) in reservations
        where excess > 0 && reservation.request.subscriber == subscriber {
            let cut = Swift.min(reservation.count, excess)
            reservations[id] = Reservation(
                count: reservation.count - cut,
                request: reservation.request
            )
            subscribers[subscriber]?.reserved -= cut
            excess -= cut
        }
    }

    private mutating func read(_ subscriber: Int, max: Int) -> [Box] {
        guard var state = subscribers[subscriber] else { return [] }
        let start = Swift.max(state.next, head)
        let count = Swift.max(0, Swift.min(max, tail - start))
        let taken = (start..<start + count).map { sequence in
            messages[sequence - head].unread -= 1
            return messages[sequence - head].value
        }
        state.next = start + count
        subscribers[subscriber] = state
        return taken
    }

    /// Wakes waiting takers, drops what every subscriber has read and admits waiting publishers
    /// into the room, until none of these makes progress.
    private mutating func settle() {
        var progressed = true
        while progressed {
            let served = serveTakers()
            while let first = messages.first, first.unread <= 0 { dropOldest() }
            progressed = admitPublishers() || served
        }
    }

    /// Wakes every waiting taker whose subscriber has enough messages no woken taker counts on,
    /// oldest first, counting those messages for it; returns whether it woke any.
    private mutating func serveTakers() -> Bool {
        var served = false
        var index = 0
        while index < takers.count {
            let taker = takers.waiters[index]
            let subscriber = taker.request.subscriber
            let need = Swift.min(taker.request.min, capacity)
            guard let available = unreserved(subscriber), available >= need else {
                index += 1
                continue
            }
            takers.waiters.remove(at: index)
            let count = Swift.min(taker.request.max, available)
            subscribers[subscriber]?.reserved += count
            reservations[taker.id] = Reservation(count: count, request: taker.request)
            wakeups.grant(taker.resume, id: taker.id)
            served = true
        }
        return served
    }

    /// Reads the messages a woken taker was woken for, leaving those other woken takers count
    /// on; interrupts the taker when its subscription has ended meanwhile.
    mutating func consume(_ id: Int) -> Resumption {
        guard let reservation = reservations.removeValue(forKey: id) else {
            preconditionFailure("a subscription taker resumed without being woken")
        }
        let request = reservation.request
        let subscriber = request.subscriber
        guard subscribers[subscriber] != nil else { return .finish(.interrupt) }
        subscribers[subscriber]?.reserved -= reservation.count
        let share = Swift.max(reservation.count, unreserved(subscriber) ?? 0)
        let count = Swift.min(request.max, share, remaining(subscriber) ?? 0)
        guard count > 0, count >= Swift.min(request.min, capacity) else {
            return .wait(request)
        }
        let taken = take(subscriber, max: count)
        return .finish(.succeed(request.batch ? taken.map(\.value) : taken[0].value))
    }

    /// Withdraws a taker; a woken one leaves the messages it was woken for to the next taker.
    mutating func cancelTaker(_ id: Int, subscriber: Int) {
        guard takers.remove(id) == nil, let reservation = reservations.removeValue(forKey: id)
        else { return }
        subscribers[subscriber]?.reserved -= reservation.count
        settle()
    }
}
