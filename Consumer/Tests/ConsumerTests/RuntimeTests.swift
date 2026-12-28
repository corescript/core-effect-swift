import Effect
import Synchronization
import Testing

@Service("consumer/Inventory")
protocol Inventory: Sendable {
    func stock(of item: String) -> Effect<Int, InventoryError, NoRequirements>
}

@Service
protocol AuditLog: Sendable {
    func record(_ entry: String) -> Effect<Void, Never, NoRequirements>
}

enum InventoryError: Error, Equatable {
    case unknown(String)
}

@Layer
struct InventoryLayer: ProvidesInventory, ProvidesAuditLog {}

private struct FixedInventory: Inventory {
    func stock(of item: String) -> Effect<Int, InventoryError, NoRequirements> {
        item == "apple" ? .succeed(3) : .fail(.unknown(item))
    }
}

private final class MemoryAuditLog: AuditLog {
    private let entries = Mutex<[String]>([])

    func record(_ entry: String) -> Effect<Void, Never, NoRequirements> {
        .sync { self.entries.withLock { $0.append(entry) } }
    }

    var recorded: [String] { entries.withLock { $0 } }
}

private func checkStock(
    of item: String
) -> Effect<Int, InventoryError, any ProvidesInventory & ProvidesAuditLog> {
    #effect {
        let inventory = #yield((any Inventory).self)
        let audit = #yield((any AuditLog).self)
        #yield(audit.record("checked \(item)"))
        return #yield(inventory.stock(of: item))
    }
}

// The managed runtime as a dependent sees it: services declared with `@Service`, a named
// `@Layer`, and a runtime that builds the layer once and releases it on `dispose()`.
@Suite("ManagedRuntime as a dependency")
struct RuntimeTests {
    @Test("Runs effects with the services of an @Layer and releases them on dispose")
    func runsWithLayerServices() async throws {
        let audit = MemoryAuditLog()
        let released = Mutex(false)
        let auditLayer = MemoryAuditLog.layer(
            Effect.acquireRelease(acquire: Effect.succeed(audit)) { _, _ in
                .sync { released.withLock { $0 = true } }
            }
        )
        let runtime = ManagedRuntime(
            layer: InventoryLayer.make(FixedInventory().asLayer(), auditLayer)
        )

        #expect(try await runtime.run(checkStock(of: "apple")) { $0 } == 3)
        await #expect(throws: InventoryError.unknown("pear")) {
            try await runtime.run(checkStock(of: "pear")) { $0 }
        }
        #expect(!released.withLock { $0 })
        await runtime.dispose()
        #expect(released.withLock { $0 })
        #expect(audit.recorded == ["checked apple", "checked pear"])
    }
}
