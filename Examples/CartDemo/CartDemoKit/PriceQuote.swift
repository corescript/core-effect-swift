import Effect

/// A supplier's price for an order, arriving after a delay.
///
/// `PriceQuote` is an effect type of the demo's own: it conforms to `Effectful`, so the shared
/// combinators (`map`, `timeout(after:)`, `retry`, …) and `Effect.race` accept it directly.
package struct PriceQuote: Effectful {
    package let supplier: String
    package let price: Int
    package let delay: Duration

    package init(supplier: String, price: Int, delay: Duration) {
        self.supplier = supplier
        self.price = price
        self.delay = delay
    }

    package var body: Effect<PriceQuote, Never, NoRequirements> {
        Effect.sleep(for: delay).as(self)
    }
}
