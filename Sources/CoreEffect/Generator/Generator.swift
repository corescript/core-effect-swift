/// What a generator produced when it was resumed: a value it yields, or the value it returns.
public enum GeneratorResult<Yield, Return> {
    /// The generator yielded this value and can be resumed.
    case yielded(Yield)
    /// The generator returned this value and is finished.
    case returned(Return)
}

extension GeneratorResult: Sendable where Yield: Sendable, Return: Sendable {}

/// A JavaScript generator: a resumable computation that yields values and returns one.
///
/// CoreScript compiles each TypeScript generator function to a final class conforming to this
/// protocol, with the body turned into a state machine. `next(_:)` resumes it with the value of
/// the `yield` it stopped at, `throw(_:)` resumes it by throwing at that `yield`, and `return(_:)`
/// resumes it by returning there, so its `finally` blocks run. An error the body throws escapes
/// from the call that resumed it.
///
/// A generator is also a Swift iterator and sequence of the values it yields, so a `for` loop
/// can drive one whose resumptions need no value.
public protocol Generator<Yield, Return, Next>: IteratorProtocol, Sequence
where Element == Yield, Iterator == Self {
    /// The type of the values the generator yields.
    associatedtype Yield
    /// The type of the value the generator returns.
    associatedtype Return
    /// The type of the values the generator is resumed with.
    associatedtype Next

    /// Resumes the generator with `value` as the result of the `yield` it stopped at.
    mutating func next(_ value: Next) throws -> GeneratorResult<Yield, Return>

    /// Resumes the generator by throwing `error` at the `yield` it stopped at.
    mutating func `throw`(_ error: Any) throws -> GeneratorResult<Yield, Return>

    /// Resumes the generator by returning `value` at the `yield` it stopped at, running its
    /// `finally` blocks; a `finally` block may still yield.
    mutating func `return`(_ value: Return) throws -> GeneratorResult<Yield, Return>
}

extension Generator where Next == Any {
    /// Resumes the generator with `()` and returns the value it yields, or `nil` once it has
    /// returned or thrown.
    public mutating func next() -> Yield? {
        guard case .yielded(let value)? = try? next(()) else { return nil }
        return value
    }
}

extension Generator where Next == Void {
    /// Resumes the generator and returns the value it yields, or `nil` once it has returned or
    /// thrown.
    public mutating func next() -> Yield? {
        guard case .yielded(let value)? = try? next(()) else { return nil }
        return value
    }
}

extension Generator where Next: ExpressibleByNilLiteral {
    /// Resumes the generator with `nil`, JavaScript's `undefined`, and returns the value it
    /// yields, or `nil` once it has returned or thrown.
    public mutating func next() -> Yield? {
        guard case .yielded(let value)? = try? next(nil) else { return nil }
        return value
    }
}

/// A non-`Error` value thrown into a generator with `throw(_:)`, carried as a Swift error.
struct GeneratorThrownValue: Error {
    let value: Box

    init(_ value: Any) {
        self.value = Box(value)
    }
}
