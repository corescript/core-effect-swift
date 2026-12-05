/// Runs effects built by index one after another on the running fiber, collecting their values.
///
/// It is a generator, so the run loop steps it without growing the call stack, however many
/// effects there are; the first failure ends it.
final class SequentialRun: Generator {
    private let count: Int
    private let make: @Sendable (Int) throws -> Effect
    private var index = 0
    private var values: [Any]?

    init(count: Int, discard: Bool, make: @escaping @Sendable (Int) throws -> Effect) {
        self.count = count
        self.make = make
        values = discard ? nil : []
        values?.reserveCapacity(count)
    }

    func next(_ value: Any) throws -> GeneratorResult<Effect, Any> {
        if index > 0 { values?.append(value) }
        guard index < count else { return .returned(values ?? ()) }
        defer { index += 1 }
        return .yielded(try make(index))
    }

    func `throw`(_ error: Any) throws -> GeneratorResult<Effect, Any> {
        index = count
        throw GeneratorThrownValue(error)
    }

    func `return`(_ value: Any) -> GeneratorResult<Effect, Any> {
        index = count
        return .returned(value)
    }
}
