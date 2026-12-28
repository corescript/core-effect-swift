import CartDemoKit
import Effect

@main
struct CartDemo {
    static func main() async throws {
        let runtime = ManagedRuntime(
            layer: ShopLayer.make(
                cartDatabaseLayer(carts: sampleCarts),
                inventoryLayer(failures: 2, stock: sampleStock),
                ConsoleAuditLog().asLayer()
            )
        )

        section("Happy path: the first run builds the shop's layers; retries recover")
        let order = try await runtime.run(checkout(cartID: "cart-1")) { $0 }
        print("  order: \(order.reservations.map { "\($0.quantity)×\($0.sku)" })")
        try await Effect.run(printReceipt(for: order))

        section("Typed failures, reported and recovered")
        await reportFailure(of: runtime, checkingOut: "cart-9")
        await reportFailure(of: runtime, checkingOut: "cart-2")
        let recovered = try await runtime.run(
            checkout(cartID: "cart-9").catch { error in
                Effect.sync { print("  recovering from: \(error)") }
                    .as(Order(cartID: "cart-9", reservations: []))
            }
        ) { $0 }
        print("  recovered with an empty order for \(recovered.cartID)")

        section("Partial provision: the caller supplies the audit log")
        try await runWithoutAuditLog()

        section("Structured concurrency")
        try await runConcurrency()

        section("Interruption runs cleanup to completion")
        try await runInterruption()

        section("Graceful shutdown: layers release in reverse order")
        await runtime.dispose()
    }

    static func section(_ title: String) {
        print("\n== \(title)")
    }

    static func reportFailure(
        of runtime: ManagedRuntime<ShopLayer, Never>,
        checkingOut cartID: String
    ) async {
        do {
            _ = try await runtime.run(checkout(cartID: cartID)) { $0 }
        } catch let error as CheckoutError {
            print("  checkout \(cartID) failed: \(error)")
        } catch {
            print("  checkout \(cartID) died: \(error)")
        }
    }
}
