extension QueueState {
    /// Takes at least `min` (at most the capacity) and at most `max` items, any remainder once the
    /// queue has ended; `nil` when the taker must wait.
    ///
    /// It sees every buffered item: a woken taker that finds too few left when it resumes waits
    /// again, as in Effect.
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
        guard capacity == 0 else { return nil }
        return takeOfferItem()
    }

    /// Takes every buffered item, or one item of a waiting offer when none is buffered.
    mutating func takeAvailable(max: Int = .max) -> [Box] {
        var taken = items.removeFirst(max)
        if taken.isEmpty, max > 0, let item = takeFromOffer() { taken = [item] }
        afterTake()
        return taken
    }

    private mutating func afterTake() {
        shrinkReservations()
        admitOffers()
        serveTakers()
        settle()
    }

    /// Lowers what woken takers expect to the items left, once an operation that does not wait
    /// took some of them, so neither the room nor the next wake-up counts items that are gone.
    mutating func shrinkReservations() {
        var excess = reservedCount - items.count
        for (id, reservation) in reservations where excess > 0 {
            let cut = Swift.min(reservation.count, excess)
            reservations[id] = Reservation(
                count: reservation.count - cut,
                request: reservation.request
            )
            reservedCount -= cut
            excess -= cut
        }
    }

    /// Wakes waiting peekers with the oldest item, and as many waiting takers, oldest first, as
    /// the items no woken taker has counted on satisfy.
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
            reservations[taker.id] = Reservation(count: count, request: taker.request)
            reservedCount += count
            wakeups.grant(taker.resume, id: taker.id)
        }
    }

    /// What a woken taker does as it resumes.
    enum Resumption: Sendable {
        /// End the take with this effect: the items, or the ending cause.
        case finish(Effect)
        /// Too few items are left, as an operation that does not wait took some: wait again.
        case wait(TakeRequest)
    }

    /// Takes the items a woken taker was woken for, from the front, leaving those other woken
    /// takers count on; fails with the ending cause once the queue is done.
    mutating func consume(_ id: Int) -> Resumption {
        guard let reservation = reservations.removeValue(forKey: id) else {
            preconditionFailure("a queue taker resumed without being woken")
        }
        reservedCount -= reservation.count
        if let cause = doneCause { return .finish(.failCause(cause)) }
        let request = reservation.request
        let share = Swift.max(reservation.count, unreserved)
        let count = Swift.min(request.max, share, items.count)
        guard count > 0, count >= (isOpen ? need(request.min) : 1) else {
            return .wait(request)
        }
        let taken = items.removeFirst(count)
        afterTake()
        return .finish(.succeed(request.batch ? taken.map(\.value) : taken[0].value))
    }

    /// Withdraws a taker; a woken one leaves the items it was woken for to the next taker.
    mutating func cancelTaker(_ id: Int) {
        guard takers.remove(id) == nil, let reservation = reservations.removeValue(forKey: id)
        else { return }
        reservedCount -= reservation.count
        guard doneCause == nil else { return }
        serveTakers()
    }
}
