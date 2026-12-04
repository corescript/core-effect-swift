extension QueueState {
    /// Takes at least `min` (at most the capacity) and at most `max` items, any remainder once the
    /// queue has ended; `nil` when the taker must wait.
    mutating func take(min: Int, max: Int) -> [Box]? {
        let enough = isOpen ? need(min) : 1
        if items.count >= enough {
            let taken = items.removeFirst(max)
            afterTake()
            return taken
        }
        guard items.isEmpty, let item = takeFromOffer() else { return nil }
        afterTake()
        return [item]
    }

    /// Takes the next item of a waiting offer directly: a queue without capacity hands items
    /// from offer to take.
    private mutating func takeFromOffer() -> Box? {
        guard capacity == 0, let offer = offers.waiters.first else { return nil }
        let item = offer.request.items[offer.request.offset]
        advanceFirstOffer()
        return item
    }

    /// Takes every buffered item, or one item of a waiting offer when nothing is buffered.
    mutating func takeAvailable(max: Int = .max) -> [Box] {
        var taken = items.removeFirst(max)
        if taken.isEmpty, max > 0, let item = takeFromOffer() { taken = [item] }
        afterTake()
        return taken
    }

    private mutating func afterTake() {
        admitOffers()
        serveTakers()
        settle()
    }

    /// Hands buffered items to waiting peekers and to every waiting taker they satisfy, oldest
    /// first.
    mutating func serveTakers() {
        if let first = items.first {
            for peeker in peekers.removeAll() {
                wakeups.resume(peeker.resume, with: .succeed(first.value))
            }
        }
        var index = 0
        while index < takers.count, !items.isEmpty {
            let taker = takers.waiters[index]
            guard items.count >= (isOpen ? need(taker.request.min) : 1) else {
                index += 1
                continue
            }
            takers.waiters.remove(at: index)
            let handed = items.removeFirst(taker.request.max)
            granted[taker.id] = Grant(items: handed, batch: taker.request.batch)
            grantedCount += handed.count
            wakeups.grant(taker.resume, id: taker.id)
        }
    }

    /// Hands the taker its granted items, then admits offers into the room they leave.
    mutating func consume(_ id: Int) -> Box {
        guard let grant = granted.removeValue(forKey: id) else {
            preconditionFailure("a queue taker consumed a grant it does not hold")
        }
        grantedCount -= grant.items.count
        if doneCause == nil { afterTake() }
        return grant.batch ? Box(grant.items.map(\.value)) : grant.items[0]
    }

    /// Withdraws a taker; items it was granted go back to the front, to the next taker.
    mutating func cancelTaker(_ id: Int) {
        guard takers.remove(id) == nil, let grant = granted.removeValue(forKey: id) else { return }
        grantedCount -= grant.items.count
        guard doneCause == nil else { return }
        items.prepend(contentsOf: grant.items)
        serveTakers()
    }
}
