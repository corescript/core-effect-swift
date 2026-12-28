/// A typed error for tests, compared by its message.
struct TestError: Error, Hashable, CustomStringConvertible {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var description: String { "TestError(\(message))" }
}

/// A reference value for tests that check identity.
final class Token: Sendable {}
