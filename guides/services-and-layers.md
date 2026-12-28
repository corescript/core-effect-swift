---
id: guide.services-and-layers
title: Services and Layers
---

# Services and Layers

## What it does

An effect states the services it needs in its third type parameter, and the Swift compiler checks that every one is provided before the effect can run. Requirements are protocol compositions: an effect of type `Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesAuditLog>` needs both services in any order, and combines with any effect that needs a subset of them. Layers describe how to build services, including services that hold resources and services that need other services. A layer builds once however many effects share it, and its resources are released when its scope closes.

Requirements exist only for the compiler: a program carries no value for them at run time. [CS-0001](https://github.com/corescript/evolution/pull/5) explains the encoding. The precise contracts are in the documentation comments of `ServiceKey`, `Layer`, `ManagedRuntime` and the macros in [`Sources/Effect`](../Sources/Effect).

## How to use it

1. Declare a service as a protocol marked `@Service("namespace/Name")`. The macro adds the requirement protocol `ProvidesName`, the key `NameService`, and, for every type that conforms to the service, the layers `instance.asLayer()` and `Type.layer(effect)`. A bare `@Service` names the service `<Module>::Name`; write the name explicitly when CoreScript code must find the same service. `@Service` on a struct makes the struct itself the service.
2. Require it by naming its requirement protocol in an effect's type: `-> Effect<Cart, LoadCartError, any ProvidesCartStore>`. Inside an effect block, `#yield(CartStore.self)` gives the service as an `any CartStore`.
3. Provide one service with `effect.providingService(CartStoreService.self, store)`, or a layer with `effect.providing(layer)`. `Layer.succeed(CartStoreService.self, store)` holds a ready value, and `Layer.effect(CartStoreService.self, make)` builds one with an effect; when `make` is a `ScopedEffect`, the resources it acquires are released when the layer's scope closes. A layer that needs other services gets them with `layer.providing(dependency)`.
4. Merge the layers of an application with a struct that lists its services: `@Layer struct AppLayer: ProvidesCartStore, ProvidesAuditLog {}`. The generated `AppLayer.make(_:_:)` takes exactly one layer per service, in order, and returns a `Layer<AppLayer, Failure, In>`. `#mergeLayers(as: (any ProvidesCartStore & ProvidesAuditLog).self, cartStoreLayer, auditLogLayer)` does the same without declaring a struct.
5. Run effects that need the application's services through a `ManagedRuntime(layer:)`. It builds the layer on the first run, shares the services with every later run, and releases them when you call `await runtime.dispose()`. `runtime.run(effect)` accepts an effect that needs exactly the layer's services or none; for an effect that needs a subset, pass the proof `{ $0 }`: `runtime.run(effect) { $0 }`.
6. To provide some services and leave the rest to the caller, use `#provideService(CartStore.self, store, to: effect, remaining: (any ProvidesAuditLog).self)`, or `#provide(layer, as: (any ProvidesCartStore).self, to: effect, remaining: (any ProvidesAuditLog).self)`, where `as:` names the services the layer provides.

## Worked example

```swift
import Effect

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

let runtime = ManagedRuntime(
    layer: AppLayer.make(
        InMemoryCartStore(carts: ["42": Cart(id: "42")]).asLayer(),
        PrintAuditLog().asLayer()
    )
)

let cart = try await runtime.run(loadCart(id: "42")) { $0 }  // prints "loaded cart 42"

do {
    _ = try await runtime.run(loadCart(id: "7")) { $0 }
} catch LoadCartError.notFound(let id) {
    print("No cart \(id)")  // No cart 7
}

await runtime.dispose()
```

Leaving out `PrintAuditLog().asLayer()`, passing the layer of another service, or running `loadCart(id:)` with `Effect.run` before providing anything does not compile.

## Limits and edge cases

- A service is identified by its ID string. Two services with the same ID replace each other in a context, and reading the replaced one dies with a `TypeMismatchDefect`; keep IDs unique, for example with a namespace prefix. Give a service the same ID in Swift and in CoreScript when both must find it.
- `#yield(CartStore.self)` gives `any CartStore`, not `some CartStore`, because the conforming type is chosen when the program runs. Swift opens the existential when you pass it to a generic parameter.
- `effect.providing(layer)` accepts a layer that cannot fail, or one whose failure type is the effect's. Recover from a layer's failure first with `layer.catch` or turn it into a defect with `layer.orDie`.
- Sharing is per memo map. Nested `providing` calls and the runs of one `ManagedRuntime` share layers that are already built; `Layer.fresh(layer)` and `providing(layer, local: true)` build anew instead.
- When a `ManagedRuntime`'s layer fails to build, the run that built it and every later run throw the layer's failure.
- `@Layer` and `#mergeLayers` take one layer per service, in the order the services are listed, and every layer must have the same failure and input types. Bring a layer that cannot fail to the others' failure type with `layer.widenFailure()`, and a layer that needs fewer services to the others' input with `layer.widen { $0 }`.
