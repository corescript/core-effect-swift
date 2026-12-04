import Effect

/// Reads carts.
@Service("shop/CartStore")
package protocol CartStore: Sendable {
    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
}

/// Holds stock for orders.
@Service("shop/InventoryClient")
package protocol InventoryClient: Sendable {
    func reserve(_ item: LineItem) -> Effect<Reservation, InventoryError, NoRequirements>
}

/// Records what the shop did, for people reading the console.
@Service
package protocol AuditLog: Sendable {
    func record(_ message: String) -> Effect<Void, Never, NoRequirements>
}

/// An audit log that prints each message on its own line.
package struct ConsoleAuditLog: AuditLog {
    package init() {}

    package func record(_ message: String) -> Effect<Void, Never, NoRequirements> {
        .sync { print("  audit: \(message)") }
    }
}

/// A cart store over a dictionary.
package struct InMemoryCartStore: CartStore {
    let carts: [String: Cart]

    package init(carts: [Cart]) {
        self.carts = Dictionary(uniqueKeysWithValues: carts.map { ($0.id, $0) })
    }

    package func find(id: String) -> Effect<Cart?, StoreError, NoRequirements> {
        .succeed(carts[id])
    }
}

/// An inventory client that is unavailable for its first `failures` calls, then reserves from
/// `stock`.
package struct FlakyInventoryClient: InventoryClient {
    let calls: Ref<Int>
    let failures: Int
    let stock: [String: Int]

    package init(calls: Ref<Int>, failures: Int, stock: [String: Int]) {
        self.calls = calls
        self.failures = failures
        self.stock = stock
    }

    @EffectFn
    package func reserve(_ item: LineItem) -> Effect<Reservation, InventoryError, NoRequirements> {
        let call = #yield(calls.updateAndGet { $0 + 1 })
        #yield(Effect.sleep(for: .milliseconds(20)))
        if call <= failures {
            print("  inventory: \(item.sku) unavailable on call \(call)")
            throw InventoryError.unavailable
        }
        guard stock[item.sku, default: 0] >= item.quantity else {
            throw InventoryError.outOfStock(sku: item.sku)
        }
        return Reservation(sku: item.sku, quantity: item.quantity)
    }
}
