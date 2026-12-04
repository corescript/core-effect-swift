import CoreEffect
import Testing

// These tests see only the library's public API: `swift-verify-consumer` runs them with
// `--disable-testable-imports`, so an `@testable import` here fails to compile.
@Suite("CoreEffect as a dependency")
struct ConsumerTests {
    @Test("Asserts the type of an erased value at a typed boundary")
    func assertsErasedValueType() throws {
        let erased = Box(["cart-1", "cart-2"])

        #expect(try erased.unbox(as: [String].self).count == 2)
        #expect(throws: TypeMismatchDefect.self) { try erased.unbox(as: Int.self) }
    }
}
