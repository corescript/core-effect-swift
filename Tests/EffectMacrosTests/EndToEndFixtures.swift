import Effect
import Synchronization

// The services, errors and helpers the end-to-end tests compile and run blocks against, written
// as a dependent writes them, with `import Effect` alone.

struct Cart: Sendable, Equatable {
    let id: String
}

enum StoreError: Error, Equatable {
    case offline
}

enum LoadCartError: Error, Equatable {
    case store(StoreError)
    case notFound(id: String)
}

@Service("shop/CartStore")
protocol CartStore: Sendable {
    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements>
}

@Service
protocol CartLogger: Sendable {
    func info(_ message: String) -> Effect<Void, Never, NoRequirements>
}

@Service("shop/Config")
struct CartConfig: Sendable {
    let limit: Int
}

enum Shop {
    @Service
    struct Settings: Sendable {
        let currency: String
    }
}

enum Greeting: ReferenceKey {
    static let id = "EffectMacrosTests::Greeting"
    static let defaultValue = "hello"
}

/// An event log that effects append to, for asserting the order things happened in.
final class EventLog: Sendable {
    private let storage = Mutex<[String]>([])

    func append(_ entry: String) {
        storage.withLock { $0.append(entry) }
    }

    var entries: [String] {
        storage.withLock { $0 }
    }

    /// An effect that appends `name` and succeeds with `value`.
    func step(_ name: String, _ value: Int) -> Effect<Int, Never, NoRequirements> {
        .sync {
            self.append(name)
            return value
        }
    }
}

struct InMemoryCartStore: CartStore {
    let carts: [String: Cart]

    func find(id: String) -> Effect<Cart?, StoreError, NoRequirements> {
        id == "offline" ? .fail(.offline) : .succeed(carts[id])
    }
}

struct RecordingLogger: CartLogger {
    let log: EventLog

    func info(_ message: String) -> Effect<Void, Never, NoRequirements> {
        .sync { log.append(message) }
    }
}

/// A custom effect type.
struct Countdown: Effectful {
    let from: Int

    var body: Effect<Int, Never, NoRequirements> { .succeed(from) }
}

/// Sequential yields, `guard`, `throw`, and the requirement channel.
func loadCart(id: String) -> Effect<Cart, LoadCartError, any ProvidesCartStore & ProvidesCartLogger>
{
    #effect {
        let store = #yield((any CartStore).self)
        let logger = #yield((any CartLogger).self)
        #yield(logger.info("loading \(id)"))
        let cart = #yield(store.find(id: id).mapError(LoadCartError.store))
        guard let cart else {
            throw LoadCartError.notFound(id: id)
        }
        return cart
    }
}

/// `loadCart` with its services provided, one at a time.
func providedLoadCart(id: String, log: EventLog) -> Effect<Cart, LoadCartError, NoRequirements> {
    let needsLogger = #provideService(
        (any CartStore).self,
        InMemoryCartStore(carts: ["42": Cart(id: "42")]),
        to: loadCart(id: id),
        remaining: (any ProvidesCartLogger).self
    )
    return #provideService((any CartLogger).self, RecordingLogger(log: log), to: needsLogger)
}
