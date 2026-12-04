import CoreEffect

/// The transform of an erased `Optional<Any>` into a `Wrapped?`, for an erased effect's `map`.
func typedOptional<Wrapped>(_: Wrapped.Type) -> @Sendable (Any) throws -> Any {
    { value in try unbox(value, as: Any?.self).map { try unbox($0, as: Wrapped.self) } as Any }
}

/// `values`, which a typed wrapper stored, as `Element`s.
func storedElements<Element>(_ values: [Any], as _: Element.Type) -> [Element] {
    values.map { storedElement($0, as: Element.self) }
}

/// `value`, which a typed wrapper stored, as an `Element`.
func storedElement<Element>(_ value: Any, as _: Element.Type) -> Element {
    guard let element = try? unbox(value, as: Element.self) else {
        preconditionFailure("A primitive of \(Element.self) holds a \(type(of: value)).")
    }
    return element
}

/// The transform of an erased `CoreEffect.Fiber` into a typed fiber, for an erased effect's
/// `map`.
func typedFiber<Success: Sendable, Failure: Error>(
    _: Success.Type,
    _: Failure.Type
) -> @Sendable (Any) throws -> Any {
    { fiber in Fiber<Success, Failure>(raw: try unbox(fiber, as: RawFiber.self)) }
}

/// The transform of an erased `Optional<CoreEffect.Fiber>` into an optional typed fiber, for an
/// erased effect's `map`.
func typedOptionalFiber<Success: Sendable, Failure: Error>(
    _: Success.Type,
    _: Failure.Type
) -> @Sendable (Any) throws -> Any {
    { value in
        try unbox(value, as: Any?.self).map { fiber in
            Fiber<Success, Failure>(raw: try unbox(fiber, as: RawFiber.self))
        } as Any
    }
}
