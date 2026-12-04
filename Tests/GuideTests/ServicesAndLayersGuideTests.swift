import Effect
import Testing

// The worked example of `guides/services-and-layers.md`, verbatim; its top-level statements run
// in the test.

struct Cart: Sendable, Equatable {
    let id: String
}

struct StoreError: Error, Equatable {}

enum LoadCartError: Error, Equatable {
    case store(StoreError)
    case notFound(id: String)
}

@Service("shop/CartStore")
protocol CartStore: Sendable {
    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
}

@Service("shop/AuditLog")
protocol AuditLog: Sendable {
    func record(_ message: String) -> Effect<Void, Never, NoRequirements>
}

struct InMemoryCartStore: CartStore {
    let carts: [String: Cart]

    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements> {
        .succeed(carts[id])
    }
}

struct PrintAuditLog: AuditLog {
    func record(_ message: String) -> Effect<Void, Never, NoRequirements> {
        .sync { print(message) }
    }
}

@Layer
struct AppLayer: ProvidesCartStore, ProvidesAuditLog {}

@EffectFn("loadCart")
func loadCart(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesAuditLog> {
    let store = #yield(CartStore.self)
    let audit = #yield(AuditLog.self)
    let cart = #yield(store.find(id: id).mapError(LoadCartError.store))
    guard let cart else {
        throw LoadCartError.notFound(id: id)
    }
    #yield(audit.record("loaded cart \(id)"))
    return cart
}

@Test func servicesAndLayersWorkedExample() async throws {
    let runtime = ManagedRuntime(
        layer: AppLayer.make(
            InMemoryCartStore(carts: ["42": Cart(id: "42")]).asLayer(),
            PrintAuditLog().asLayer()
        )
    )

    let cart = try await runtime.run(loadCart(id: "42")) { $0 }  // prints "loaded cart 42"
    #expect(cart == Cart(id: "42"))

    var missing: String?
    do {
        _ = try await runtime.run(loadCart(id: "7")) { $0 }
    } catch LoadCartError.notFound(let id) {
        print("No cart \(id)")  // No cart 7
        missing = id
    }
    #expect(missing == "7")

    await runtime.dispose()
}
