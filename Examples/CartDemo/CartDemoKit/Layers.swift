import Effect

/// A cart store layer that opens a connection pool and then prepares its statements when it is
/// built, and releases them in reverse order when the layer's scope closes.
package func cartDatabaseLayer(
    carts: [Cart]
) -> Layer<any ProvidesCartStore, Never, NoRequirements> {
    InMemoryCartStore.layer(
        #scopedEffect {
            #yield(
                Effect.acquireRelease(
                    acquire: Effect.sync { print("  open: cart database pool") },
                    release: { _, _ in Effect.sync { print("  close: cart database pool") } }
                )
            )
            #yield(
                Effect.acquireRelease(
                    acquire: Effect.sync { print("  prepare: cart queries") },
                    release: { _, _ in Effect.sync { print("  finalize: cart queries") } }
                )
            )
            return InMemoryCartStore(carts: carts)
        }
    )
}

/// An inventory layer whose client is unavailable for its first `failures` calls, connecting on
/// build and disconnecting on release.
package func inventoryLayer(
    failures: Int,
    stock: [String: Int]
) -> Layer<any ProvidesInventoryClient, Never, NoRequirements> {
    FlakyInventoryClient.layer(
        #scopedEffect {
            let calls = #yield(Ref.make(0))
            #yield(
                Effect.acquireRelease(
                    acquire: Effect.sync { print("  connect: inventory") },
                    release: { _, _ in Effect.sync { print("  disconnect: inventory") } }
                )
            )
            return FlakyInventoryClient(calls: calls, failures: failures, stock: stock)
        }
    )
}

/// The demo shop's carts.
package let sampleCarts = [
    Cart(
        id: "cart-1",
        items: [LineItem(sku: "kettle", quantity: 1), LineItem(sku: "mug", quantity: 4)]
    ),
    Cart(id: "cart-2", items: [LineItem(sku: "teapot", quantity: 1)]),
]

/// The demo shop's stock.
package let sampleStock = ["kettle": 3, "mug": 12, "teapot": 0]

/// Prints an order's receipt on a printer that is connected only while the block runs.
package func printReceipt(for order: Order) -> Effect<Void, Never, NoRequirements> {
    #scoped {
        let printer = #yield(
            Effect.acquireRelease(
                acquire: Effect.sync {
                    print("  printer: connected")
                    return ReceiptPrinter()
                },
                release: { _, _ in Effect.sync { print("  printer: disconnected") } }
            )
        )
        #yield(Effect.sync { printer.print(order) })
    }
}

/// A receipt printer that writes to the console.
package struct ReceiptPrinter: Sendable {
    func print(_ order: Order) {
        let lines = order.reservations.map { "\($0.quantity)× \($0.sku)" }
        Swift.print("  printer: receipt for \(order.cartID): \(lines.joined(separator: ", "))")
    }
}
