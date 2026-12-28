import CoreEffect
import Synchronization

/// What one run of a scenario shares: its event log, its references and its named layers.
final class ScenarioRun: Sendable {
    private let events = Mutex<[String]>([])
    let layers: [String: JSON]
    private let references: [String: Reference]
    private let namedLayers = Mutex<[String: Layer]>([:])

    init(_ scenario: Scenario) {
        let defaults = scenario.references ?? [:]
        references = defaults.reduce(into: [:]) { references, entry in
            let value = entry.value
            references[entry.key] = Reference(entry.key) { value }
        }
        layers = scenario.layers ?? [:]
    }

    /// The reference named `name`, or `nil` when the scenario names it a service.
    func reference(_ name: String) -> Reference? {
        references[name]
    }

    /// The layer named `name`, one value for the whole run; `make` interprets its node the first
    /// time the run asks for it.
    func layer(named name: String, _ make: (JSON) throws -> Layer) throws -> Layer {
        if let layer = namedLayers.withLock({ $0[name] }) { return layer }
        guard let node = layers[name] else { throw ConformanceError("no layer is named \(name)") }
        let layer = try make(node)
        return namedLayers.withLock { named in
            if let existing = named[name] { return existing }
            named[name] = layer
            return layer
        }
    }

    /// An effect that appends `label` to the event log when it runs and succeeds with null.
    func record(_ label: String) -> Effect {
        .sync {
            self.events.withLock { $0.append(label) }
            return JSON.null
        }
    }

    /// The event log so far.
    var recordedEvents: [String] {
        events.withLock { $0 }
    }
}

/// The lexical environment of a program: the run, the names bound so far and the innermost
/// mask's `restore`.
struct Environment: Sendable {
    let run: ScenarioRun
    private var bindings: [String: Box] = [:]
    private(set) var restore: (@Sendable (Effect) -> Effect)?

    init(run: ScenarioRun) {
        self.run = run
    }

    /// The environment with `value` bound to `name`; unchanged when `name` is `nil`.
    func binding(_ name: String?, to value: Any) -> Environment {
        guard let name else { return self }
        var copy = self
        copy.bindings[name] = Box(value)
        return copy
    }

    func restoring(with restore: @escaping @Sendable (Effect) -> Effect) -> Environment {
        var copy = self
        copy.restore = restore
        return copy
    }

    /// The value bound to `name`.
    func value(_ name: String) throws -> Any {
        guard let value = bindings[name] else { throw ConformanceError("\"\(name)\" is not bound") }
        return value.value
    }

    /// The handle of type `Handle` bound to `name`.
    func handle<Handle>(_ name: String, as type: Handle.Type) throws -> Handle {
        guard let handle = try value(name) as? Handle else {
            throw ConformanceError("\"\(name)\" is not a \(Handle.self)")
        }
        return handle
    }

    /// Maps the program node `node` onto `CoreEffect`.
    func interpret(_ node: JSON) throws -> Effect {
        let op = try node.field("op").stringValue()
        guard let opcode = Opcodes.all[op] else { throw ConformanceError("unknown opcode \(op)") }
        return try opcode(node, self)
    }
}

/// A fixture the adapter cannot interpret.
struct ConformanceError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

extension JSON {
    /// The field `key` of an object node, which must be present.
    func field(_ key: String) throws -> JSON {
        guard let value = self[key] else { throw ConformanceError("missing field \(key)") }
        return value
    }

    func stringValue() throws -> String {
        guard let string else { throw ConformanceError("\(self) is not a string") }
        return string
    }

    func numberValue() throws -> Double {
        guard let number else { throw ConformanceError("\(self) is not a number") }
        return number
    }

    func arrayValue() throws -> [JSON] {
        guard let array else { throw ConformanceError("\(self) is not an array") }
        return array
    }
}
