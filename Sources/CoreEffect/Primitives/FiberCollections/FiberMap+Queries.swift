import Synchronization

extension FiberMap {
    /// An effect that succeeds with the fiber under `key` as an `Optional<Fiber>`, `nil` when
    /// the key holds none.
    public func fiber(forKey key: some Hashable & Sendable) -> Effect {
        .sync { self.lookup(key) as Any }
    }

    /// An effect that succeeds with whether `key` holds a fiber.
    public func contains(key: some Hashable & Sendable) -> Effect {
        .sync { self.lookup(key) != nil }
    }

    /// An effect that interrupts the fiber under `key`, if any, and waits for it to end; the
    /// fiber leaves the map as it does.
    public func remove(forKey key: some Hashable & Sendable) -> Effect {
        .suspend {
            guard let fiber = self.lookup(key) else { return .void }
            return fiber.interrupt(as: FiberCollection.internalFiberID).asVoid
        }
    }

    /// An effect that interrupts every fiber under a key and waits for them to end.
    public var clear: Effect {
        .suspend {
            let fibers = self.state.withLock { Array($0.fibers.values) }
            return Fiber.interruptAll(fibers, as: FiberCollection.internalFiberID)
        }
    }

    /// An effect that succeeds with the number of keys that hold a fiber.
    public var count: Effect {
        .sync { self.state.withLock { $0.fibers.count } }
    }

    /// An effect that waits until a held fiber fails, then fails as it did, or until the map
    /// closes, then succeeds.
    ///
    /// Which failures count is chosen per fiber; see
    /// ``setSync(_:forKey:onlyIfMissing:propagatesInterruption:)``.
    public var join: Effect {
        failure.awaitValue
    }

    /// An effect that waits until no key holds a fiber or the map is closed.
    public var awaitEmpty: Effect {
        .suspend {
            guard let fiber = self.state.withLock({ $0.fibers.values.first }) else {
                return .void
            }
            return fiber.await.flatMap { _ in self.awaitEmpty }
        }
    }

    private func lookup(_ key: some Hashable & Sendable) -> Fiber? {
        state.withLock { $0.fibers[AnyHashable(key)] }
    }
}
