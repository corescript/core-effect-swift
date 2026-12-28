/// A partitioned semaphore's state machine, run under its lock.
///
/// A request that cannot be met at once takes the free permits, then waits in its key's
/// partition for the rest. Released permits go to the partitions round-robin, one request at a
/// time; a request that is only partly met keeps receiving until it is complete.
struct PartitionedState {
    struct Waiter {
        let id: Int
        let permits: Int
        var needed: Int
        let resume: @Sendable (Effect) -> Void
    }

    let capacity: Int
    var available: Int
    private var waitingPermits = 0
    private var partitions: [AnyHashable: [Waiter]] = [:]
    /// The keys with waiting requests, in the order they started waiting.
    private var order: [AnyHashable] = []
    /// The index in `order` of the partition served next.
    private var cursor = 0
    /// The key whose oldest request is partly met and receives released permits first.
    private var partial: AnyHashable?
    private var owners: [Int: AnyHashable] = [:]
    private var granted: [Int: Int] = [:]
    private var nextID = 0
    var wakeups = Wakeups()

    init(capacity: Int) {
        self.capacity = capacity
        available = capacity
    }

    /// Takes `count` permits for `key` at once, returning `nil`, or takes what is free and
    /// returns the ID under which the request waits for the rest.
    mutating func take(
        _ count: Int,
        forKey key: AnyHashable,
        _ resume: @escaping @Sendable (Effect) -> Void
    ) -> Int? {
        if available >= count {
            available -= count
            return nil
        }
        let id = nextID
        nextID += 1
        let waiter = Waiter(id: id, permits: count, needed: count - available, resume: resume)
        available = 0
        waitingPermits += waiter.needed
        if partitions[key] == nil { order.append(key) }
        partitions[key, default: []].append(waiter)
        owners[id] = key
        return id
    }

    mutating func takeIfAvailable(_ count: Int) -> Bool {
        guard available >= count else { return false }
        available -= count
        return true
    }

    /// Hands `count` released permits to waiting requests round-robin across partitions and
    /// returns the number of permits then free.
    mutating func release(_ count: Int) -> Int {
        var pending = max(0, count)
        while pending > 0, waitingPermits > 0, let key = nextPartition(),
            var waiter = partitions[key]?.first
        {
            let grant = min(waiter.needed, pending)
            waiter.needed -= grant
            waitingPermits -= grant
            pending -= grant
            guard waiter.needed == 0 else {
                partitions[key]?[0] = waiter
                partial = key
                continue
            }
            partial = nil
            removeWaiter(waiter.id, from: key)
            granted[waiter.id] = waiter.permits
            wakeups.grant(waiter.resume, id: waiter.id)
        }
        if waitingPermits == 0 { available = min(capacity, available + pending) }
        return available
    }

    private mutating func nextPartition() -> AnyHashable? {
        if let partial { return partial }
        guard !order.isEmpty else { return nil }
        if cursor >= order.count { cursor = 0 }
        defer { cursor += 1 }
        return order[cursor]
    }

    private mutating func removeWaiter(_ id: Int, from key: AnyHashable) {
        owners[id] = nil
        partitions[key]?.removeAll { $0.id == id }
        guard partitions[key]?.isEmpty == true, let index = order.firstIndex(of: key) else {
            return
        }
        partitions[key] = nil
        order.remove(at: index)
        if index < cursor { cursor -= 1 }
    }

    mutating func consume(_ id: Int) {
        guard granted.removeValue(forKey: id) != nil else {
            preconditionFailure(
                "a partitioned semaphore waiter consumed permits it was not granted"
            )
        }
    }

    /// Withdraws a request, giving back the permits it had accumulated or been granted.
    mutating func cancel(_ id: Int) {
        if let permits = granted.removeValue(forKey: id) {
            _ = release(permits)
            return
        }
        guard let key = owners[id], let waiter = partitions[key]?.first(where: { $0.id == id })
        else { return }
        if partial == key, partitions[key]?.first?.id == id { partial = nil }
        removeWaiter(id, from: key)
        waitingPermits -= waiter.needed
        _ = release(waiter.permits - waiter.needed)
    }
}
