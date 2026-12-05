import Foundation
import Testing

/// One runtime scenario of the conformance suite: a program and the outcome it must produce.
struct Scenario: Decodable, Sendable, CustomTestStringConvertible {
    struct Expected: Decodable, Sendable {
        let exit: JSON
        let events: [String]
    }

    let id: String
    let capabilities: Set<String>
    let references: [String: JSON]?
    let layers: [String: JSON]?
    let program: JSON
    let expected: Expected

    var testDescription: String { id }
}

/// The vendored fixtures under `Fixtures/scenarios`, read from the test bundle.
enum ScenarioFixtures {
    /// Every scenario, ordered by ID.
    static let all: [Scenario] = {
        guard
            let root = Bundle.module.url(forResource: "Fixtures", withExtension: nil)?
                .appending(path: "scenarios"),
            let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        else { return [] }
        let decoder = JSONDecoder()
        return files.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(Scenario.self, from: data)
            }
            .sorted { $0.id < $1.id }
    }()

    /// The scenarios whose capabilities this adapter implements, all of which must pass.
    static var runnable: [Scenario] {
        all.filter { $0.capabilities.isSubset(of: Opcodes.claimedCapabilities) }
    }
}
