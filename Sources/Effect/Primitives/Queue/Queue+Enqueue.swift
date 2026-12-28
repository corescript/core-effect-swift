import CoreEffect

extension Queue {
    /// An effect that offers `element` and succeeds with whether the queue accepted it.
    ///
    /// A full suspending queue makes the offer wait, interruptibly, for room; an interrupted
    /// offer does not enqueue its item. A queue that has ended rejects it.
    public func offer(_ element: Element) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.offer(element), as: Bool.self)
    }

    /// Offers `element` at once and returns whether the queue accepted it.
    public func offerSync(_ element: Element) -> Bool {
        raw.offerSync(element)
    }

    /// An effect that offers `elements` in order and succeeds with those the queue did not
    /// accept.
    public func offerAll(
        _ elements: some Sequence<Element>
    ) -> Effect<[Element], Never, NoRequirements> {
        Effect(raw: raw.offerAll(elements.map { $0 as Any }).map(typedArray(Element.self)))
    }

    /// Offers `elements` in order at once and returns those the queue did not accept.
    public func offerAllSync(_ elements: some Sequence<Element>) -> [Element] {
        storedElements(raw.offerAllSync(elements.map { $0 as Any }), as: Element.self)
    }

    /// An effect that ends the queue with `cause` and succeeds with whether it was open.
    public func failCause(_ cause: Cause<Failure>) -> Effect<Bool, Never, NoRequirements> {
        typed(raw.failCause(cause.erasingDone), as: Bool.self)
    }

    /// Ends the queue with `cause` at once; returns whether it was open.
    public func failCauseSync(_ cause: Cause<Failure>) -> Bool {
        raw.failCauseSync(cause.erasingDone)
    }

    /// An effect that ends the queue with an interruption by the current fiber, letting takers
    /// drain it first, and succeeds with whether it was open.
    public var interrupt: Effect<Bool, Never, NoRequirements> {
        typed(raw.interrupt, as: Bool.self)
    }

    /// An effect that shuts the queue down and succeeds with whether it was not already done.
    public var shutdown: Effect<Bool, Never, NoRequirements> {
        typed(raw.shutdown, as: Bool.self)
    }

    /// Shuts the queue down at once; returns whether it was not already done.
    public func shutdownSync() -> Bool {
        raw.shutdownSync()
    }
}
