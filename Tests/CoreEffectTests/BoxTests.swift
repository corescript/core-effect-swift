import CoreEffect
import Testing

@Suite("Box")
struct BoxTests {
    @Test("Unboxing as the boxed type returns the value")
    func unboxesMatchingType() throws {
        let box = Box([1, 2, 3])
        #expect(try box.unbox(as: [Int].self) == [1, 2, 3])
    }

    @Test("Unboxing as another type throws a defect naming both types")
    func reportsMismatch() {
        let box = Box("42")
        #expect(throws: TypeMismatchDefect(expected: Int.self, actual: String.self)) {
            try box.unbox(as: Int.self)
        }
    }
}
