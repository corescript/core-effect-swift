import Effect

/// The services a checkout needs.
@Layer
package struct ShopLayer: ProvidesCartStore, ProvidesInventoryClient, ProvidesAuditLog {}

/// The requirements of an effect that needs every service of the shop.
package typealias ShopServices = any ProvidesCartStore & ProvidesInventoryClient & ProvidesAuditLog

/// Loads a cart, failing when it does not exist.
@EffectFn
package func loadCart(id: String) -> Effect<Cart, CheckoutError, any ProvidesCartStore> {
    let store = #yield(CartStore.self)
    let cart = #yield(store.find(id: id).mapError(CheckoutError.store))
    guard let cart else {
        throw CheckoutError.cartNotFound(id: id)
    }
    return cart
}

/// Reserves one line item, retrying while the inventory service is unavailable.
package func reserveWithRetry(
    _ item: LineItem
) -> Effect<Reservation, CheckoutError, any ProvidesInventoryClient> {
    #effect {
        let inventory = #yield(InventoryClient.self)
        return #yield(
            inventory.reserve(item)
                .retry(
                    Schedule.exponential(base: .milliseconds(50))
                        .while { $0.input == .unavailable }
                        .upTo(times: 4)
                )
                .mapError(CheckoutError.inventory)
        )
    }
}

/// Checks out a cart: loads it, reserves every line two at a time, and records the order.
@EffectFn
package func checkout(cartID: String) -> Effect<Order, CheckoutError, ShopServices> {
    let audit = #yield(AuditLog.self)
    let cart = #yield(loadCart(id: cartID))
    let skus = cart.items.map(\.sku).joined(separator: ", ")
    #yield(audit.record("checking out \(cart.id): \(skus)"))
    let reservations = #yield(
        Effect.forEach(cart.items, concurrency: .bounded(2)) { reserveWithRetry($0) }
            .timeoutOrNil(after: .seconds(2))
    )
    guard let reservations else {
        throw CheckoutError.timedOut
    }
    #yield(audit.record("reserved \(reservations.map(\.sku).joined(separator: ", "))"))
    return Order(cartID: cart.id, reservations: reservations)
}
