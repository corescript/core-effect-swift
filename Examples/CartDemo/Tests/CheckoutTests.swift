import CartDemoKit
import Effect
import EffectTesting
import Testing

/// The demo's checkout, run deterministically on virtual time: the same effects `swift run
/// CartDemo` runs on the real clock, with the retries' backoff observed at exact instants.
@Suite("CartDemo checkout")
struct CheckoutTests {
    @Test("An unavailable inventory is retried with exponential backoff on virtual time")
    func retriesWithBackoff() async throws {
        let program: Effect<Reservation, CheckoutError, NoRequirements> =
            #effect(failing: CheckoutError.self) {
                let calls = #yield(Ref.make(0))
                let inventory = FlakyInventoryClient(calls: calls, failures: 2, stock: sampleStock)
                let fiber = #yield(
                    reserveWithRetry(LineItem(sku: "kettle", quantity: 1))
                        .providingService(InventoryClientService.self, inventory)
                        .forkChild()
                )
                // The first call takes 20 ms and fails; the retry waits 50 ms.
                #yield(TestClock.advance(by: .milliseconds(20)))
                #expect(#yield(calls.get) == 1)
                // The second call starts at 70 ms and fails at 90 ms; the retry waits 100 ms.
                #yield(TestClock.advance(by: .milliseconds(70)))
                #expect(#yield(calls.get) == 2)
                // The third call starts at 190 ms and succeeds at 210 ms.
                #yield(TestClock.advance(by: .milliseconds(120)))
                #expect(#yield(calls.get) == 3)
                return #yield(fiber.join)
            }
        let reservation = try await runEffectTest(program)
        #expect(reservation == Reservation(sku: "kettle", quantity: 1))
    }

    @Test("A checkout fails with the typed error of a missing cart")
    func missingCart() async throws {
        let program = checkout(cartID: "cart-9").providing(
            ShopLayer.make(
                InMemoryCartStore(carts: sampleCarts).asLayer(),
                AlwaysInStock().asLayer(),
                SilentAuditLog().asLayer()
            )
        ) { $0 }
        await #expect(throws: CheckoutError.cartNotFound(id: "cart-9")) {
            try await runEffectTest(program)
        }
    }

    @Test("Out-of-stock inventory fails the checkout without retrying")
    func outOfStock() async throws {
        let program: Effect<Order, CheckoutError, NoRequirements> =
            #effect(failing: CheckoutError.self) {
                let calls = #yield(Ref.make(0))
                let inventory = FlakyInventoryClient(calls: calls, failures: 0, stock: sampleStock)
                let shop = ShopLayer.make(
                    InMemoryCartStore(carts: sampleCarts).asLayer(),
                    inventory.asLayer(),
                    SilentAuditLog().asLayer()
                )
                let fiber = #yield(checkout(cartID: "cart-2").providing(shop) { $0 }.forkChild())
                #yield(TestClock.advance(by: .seconds(1)))
                #expect(#yield(calls.get) == 1)
                return #yield(fiber.join)
            }
        await #expect(throws: CheckoutError.inventory(.outOfStock(sku: "teapot"))) {
            try await runEffectTest(program)
        }
    }
}

/// An audit log that records nothing.
struct SilentAuditLog: AuditLog {
    func record(_ message: String) -> Effect<Void, Never, NoRequirements> {
        .void
    }
}

/// An inventory that reserves everything at once.
struct AlwaysInStock: InventoryClient {
    func reserve(_ item: LineItem) -> Effect<Reservation, InventoryError, NoRequirements> {
        .succeed(Reservation(sku: item.sku, quantity: item.quantity))
    }
}
