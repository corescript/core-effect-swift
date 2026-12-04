/// A pubsub's state machine, free of waiting: every operation runs under the pubsub's lock and
/// leaves the resumptions it decides in `wakeups`.
///
/// Messages are numbered in publish order. Each subscriber reads from its own position, and a
/// message stays buffered, counted against the capacity, until every subscriber that was
/// subscribed when it was published has read it. Messages handed to a waiting taker count as read;
/// a taker interrupted before it receives them puts them back at the front of its subscriber.
struct PubSubState {
    struct Entry {
        let value: Box
        var unread: Int
    }

    struct Subscriber {
        /// The number of the next message this subscriber reads.
        var next: Int
        /// Messages given back by interrupted takers, read before `next`.
        var returned = FIFOBuffer<Box>()
    }

    struct TakeRequest {
        let subscriber: Int
        let min: Int
        let max: Int
        let batch: Bool
    }

    struct Grant {
        let items: [Box]
        let batch: Bool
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
    var granted: [Int: Grant] = [:]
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

    /// The number of messages `subscriber` has left to read, or `nil` when it is not subscribed.
    func remaining(_ subscriber: Int) -> Int? {
        guard let state = subscribers[subscriber] else { return nil }
        return state.returned.count + tail - Swift.max(state.next, head)
    }

    /// Reads up to `max` messages for `subscriber`, oldest first, and settles the buffer.
    mutating func take(_ subscriber: Int, max: Int) -> [Box] {
        defer { settle() }
        return read(subscriber, max: max)
    }

    private mutating func read(_ subscriber: Int, max: Int) -> [Box] {
        guard var state = subscribers[subscriber] else { return [] }
        var taken = state.returned.removeFirst(max)
        let start = Swift.max(state.next, head)
        let count = Swift.min(max - taken.count, tail - start)
        for sequence in start..<start + count {
            taken.append(messages[sequence - head].value)
            messages[sequence - head].unread -= 1
        }
        state.next = start + count
        subscribers[subscriber] = state
        return taken
    }

    /// Hands messages to waiting takers, drops what every subscriber has read and admits waiting
    /// publishers into the room, until none of these makes progress.
    private mutating func settle() {
        var progressed = true
        while progressed {
            let served = serveTakers()
            while let first = messages.first, first.unread <= 0 { dropOldest() }
            progressed = admitPublishers() || served
        }
    }

    /// Hands messages to every waiting taker whose subscriber has enough to read, oldest first;
    /// returns whether it served any.
    private mutating func serveTakers() -> Bool {
        var served = false
        var index = 0
        while index < takers.count {
            let taker = takers.waiters[index]
            let need = Swift.min(taker.request.min, capacity)
            guard let remaining = remaining(taker.request.subscriber), remaining >= need else {
                index += 1
                continue
            }
            takers.waiters.remove(at: index)
            let items = read(taker.request.subscriber, max: taker.request.max)
            granted[taker.id] = Grant(items: items, batch: taker.request.batch)
            wakeups.grant(taker.resume, id: taker.id)
            served = true
        }
        return served
    }

    mutating func consume(_ id: Int) -> Box {
        guard let grant = granted.removeValue(forKey: id) else {
            preconditionFailure("a subscription taker consumed a grant it does not hold")
        }
        return grant.batch ? Box(grant.items.map(\.value)) : grant.items[0]
    }

    /// Withdraws a taker; messages it was granted go back to the front of its subscriber.
    mutating func cancelTaker(_ id: Int, subscriber: Int) {
        guard takers.remove(id) == nil, let grant = granted.removeValue(forKey: id) else { return }
        subscribers[subscriber]?.returned.prepend(contentsOf: grant.items)
        settle()
    }
}
