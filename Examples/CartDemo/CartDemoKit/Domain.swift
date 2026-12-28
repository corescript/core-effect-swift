/// A shopping cart and the items in it.
package struct Cart: Sendable, Equatable {
    package let id: String
    package let items: [LineItem]

    package init(id: String, items: [LineItem]) {
        self.id = id
        self.items = items
    }
}

/// One product and how many of it a cart holds.
package struct LineItem: Sendable, Equatable {
    package let sku: String
    package let quantity: Int

    package init(sku: String, quantity: Int) {
        self.sku = sku
        self.quantity = quantity
    }
}

/// Stock held for one line item until the order ships.
package struct Reservation: Sendable, Equatable {
    package let sku: String
    package let quantity: Int

    package init(sku: String, quantity: Int) {
        self.sku = sku
        self.quantity = quantity
    }
}

/// A completed checkout.
package struct Order: Sendable, Equatable {
    package let cartID: String
    package let reservations: [Reservation]

    package init(cartID: String, reservations: [Reservation]) {
        self.cartID = cartID
        self.reservations = reservations
    }
}

/// The cart store could not be read.
package struct StoreError: Error, Equatable {}

/// Why the inventory service refused a reservation.
package enum InventoryError: Error, Equatable {
    /// The service is briefly unavailable; trying again later can succeed.
    case unavailable
    /// There is not enough stock of the product.
    case outOfStock(sku: String)
}

/// Why a checkout failed.
package enum CheckoutError: Error, Equatable, CustomStringConvertible {
    case store(StoreError)
    case cartNotFound(id: String)
    case inventory(InventoryError)
    case timedOut

    package var description: String {
        switch self {
        case .store: "the cart store is unreachable"
        case .cartNotFound(let id): "there is no cart \(id)"
        case .inventory(.unavailable): "the inventory stayed unavailable"
        case .inventory(.outOfStock(let sku)): "\(sku) is out of stock"
        case .timedOut: "the inventory did not answer in time"
        }
    }
}
