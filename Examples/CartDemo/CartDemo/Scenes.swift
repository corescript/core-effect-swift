import CartDemoKit
import Effect

extension CartDemo {
    /// Provides the audit log by itself and leaves the cart store and inventory to a merged layer.
    static func runWithoutAuditLog() async throws {
        let needsStoreAndInventory = #provideService(
            AuditLog.self,
            ConsoleAuditLog(),
            to: checkout(cartID: "cart-1"),
            remaining: (any ProvidesCartStore & ProvidesInventoryClient).self
        )
        let storeAndInventory = #mergeLayers(
            as: (any ProvidesCartStore & ProvidesInventoryClient).self,
            cartDatabaseLayer(carts: sampleCarts),
            inventoryLayer(failures: 0, stock: sampleStock)
        )
        let order = try await Effect.run(needsStoreAndInventory.providing(storeAndInventory))
        print("  order for \(order.cartID) with \(order.reservations.count) reservations")
    }

    /// Loads carts together, races two price quotes, and drains a queue on a child fiber.
    static func runConcurrency() async throws {
        let carts = try await Effect.run(
            Effect.all(sampleCarts.map { loadCart(id: $0.id) }, concurrency: .unbounded)
                .providing(cartDatabaseLayer(carts: sampleCarts))
        )
        print("  loaded \(carts.map(\.id)) concurrently")

        let quote = try await Effect.run(
            Effect.race(
                PriceQuote(supplier: "north", price: 42, delay: .milliseconds(80)),
                PriceQuote(supplier: "south", price: 39, delay: .milliseconds(10))
            )
        )
        print("  fastest quote: \(quote.price) from \(quote.supplier)")

        let packed = try await Effect.run(packOrders(["cart-1", "cart-2", "cart-3"]))
        print("  packer finished \(packed) orders")
    }

    /// Feeds order IDs to a packer on a child fiber through a queue and waits for it to finish.
    @EffectFn
    static func packOrders(_ cartIDs: [String]) -> Effect<Int, Never, NoRequirements> {
        let queue = #yield(Queue<String, Never>.bounded(capacity: 1))
        let packed = #yield(Ref.make(0))
        let finished = #yield(Deferred<Int, Never>.make())
        _ = #yield(
            #effect {
                for _ in cartIDs {
                    let cartID = #yield(queue.take)
                    let count = #yield(packed.updateAndGet { $0 + 1 })
                    print("  packed \(cartID) (\(count))")
                }
                _ = #yield(finished.succeed(#yield(packed.get)))
            }
            .forkChild()
        )
        for cartID in cartIDs {
            _ = #yield(queue.offer(cartID))
        }
        return #yield(finished.awaitValue)
    }

    /// Interrupts a fiber mid-work: its uninterruptible cleanup finishes before `interrupt`
    /// returns, and Swift task cancellation does the same through `Effect.run`.
    static func runInterruption() async throws {
        try await Effect.run(
            #effect {
                let started = #yield(Deferred<Void, Never>.make())
                let fiber = #yield(
                    syncWarehouse(started: started).forkChild()
                )
                #yield(started.awaitValue)
                print("  interrupting the warehouse sync")
                _ = #yield(fiber.interrupt)
                print("  interrupt returned after cleanup")
            }
        )

        let task = Task {
            try await Effect.run(syncWarehouse(started: Deferred()))
        }
        try await Task.sleep(for: .milliseconds(50))
        print("  cancelling the Swift task")
        task.cancel()
        _ = await task.result
        print("  task finished after cleanup")
    }

    /// Syncs forever, flushing its buffer when it stops, however it stops.
    static func syncWarehouse(
        started: Deferred<Void, Never>
    ) -> Effect<Never, Never, NoRequirements> {
        #effect {
            _ = #yield(started.succeed(()))
            return #yield(Effect.never)
        }
        .onInterrupt { _ in Effect.sync { print("  warehouse sync interrupted") } }
        .ensuring(
            #effect {
                #yield(Effect.sleep(for: .milliseconds(30)))
                print("  warehouse buffer flushed")
            }
        )
    }
}
