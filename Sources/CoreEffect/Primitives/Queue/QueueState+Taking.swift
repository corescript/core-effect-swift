extension QueueState {
    /// Takes at least `min` (at most the capacity) and at most `max` unreserved items, any
    /// remainder once the queue has ended; `nil` when the taker must wait.
    mutating func take(min: Int, max: Int) -> [Box]? {
        let enough = isOpen ? need(min) : 1
        if unreserved >= enough {
            let taken = items.removeFirst(Swift.min(max, unreserved))
            afterTake()
            return taken
        }
        guard unreserved <= 0, let item = takeFromOffer() else { return nil }
        afterTake()
        return [item]
    }

    /// Takes the next item of a waiting offer directly: a queue without capacity hands items
    /// from offer to take.
    private mutating func takeFromOffer() -> Box? {
        guard capacity == 0 else { return nil }
        return takeOfferItem()
    }

    /// Takes every unreserved item, or one item of a waiting offer when none is buffered.
    mutating func takeAvailable(max: Int = .max) -> [Box] {
        var taken = items.removeFirst(Swift.min(max, Swift.max(0, unreserved)))
        if taken.isEmpty, max > 0, unreserved <= 0, let item = takeFromOffer() { taken = [item] }
        afterTake()
        return taken
    }

    private mutating func afterTake() {
        admitOffers()
        serveTakers()
        settle()
    }

    /// Wakes waiting peekers with the oldest item, and every waiting taker the unreserved items
    /// satisfy, oldest first, reserving those items for it.
    mutating func serveTakers() {
        if let first = items.first {
            for peeker in peekers.removeAll() {
                wakeups.resume(peeker.resume, with: .succeed(first.value))
            }
        }
        var index = 0
        while index < takers.count, unreserved > 0 {
            let taker = takers.waiters[index]
            guard unreserved >= (isOpen ? need(taker.request.min) : 1) else {
                index += 1
                continue
            }
            takers.waiters.remove(at: index)
            let count = Swift.min(taker.request.max, unreserved)
            reservations[taker.id] = Reservation(count: count, batch: taker.request.batch)
            reservedCount += count
            wakeups.grant(taker.resume, id: taker.id)
        }
    }

    /// Takes the items reserved for a woken taker from the front, then admits offers into the
    /// room they leave; fails with the ending cause once the queue is done.
    mutating func consume(_ id: Int) -> Effect {
        guard let reservation = reservations.removeValue(forKey: id) else {
            preconditionFailure("a queue taker took items it had not reserved")
        }
        reservedCount -= reservation.count
        if let cause = doneCause { return .failCause(cause) }
        let taken = items.removeFirst(reservation.count)
        afterTake()
        return .succeed(reservation.batch ? taken.map(\.value) : taken[0].value)
    }

    /// Withdraws a taker; items reserved for it go to the next taker.
    mutating func cancelTaker(_ id: Int) {
        guard takers.remove(id) == nil, let reservation = reservations.removeValue(forKey: id)
        else { return }
        reservedCount -= reservation.count
        guard doneCause == nil else { return }
        serveTakers()
    }
}
