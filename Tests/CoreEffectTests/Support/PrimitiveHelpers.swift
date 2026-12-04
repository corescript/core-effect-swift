import CoreEffect

/// Runs `effect` and returns its `[Any]` value as integers.
func ints(_ effect: Effect) async throws -> [Int] {
    try await value(effect, as: [Any].self).map { try Box($0).unbox(as: Int.self) }
}

/// The wrapped value of an `Optional<Any>` that erased code returned as `Any`.
func unwrapped(_ value: Any) -> Any? {
    let mirror = Mirror(reflecting: value)
    guard mirror.displayStyle == .optional else { return value }
    return mirror.children.first?.value
}

extension Fiber {
    /// Waits for the fiber and returns whether it ended interrupted.
    var wasInterrupted: Bool {
        get async { await awaitExit().hasInterrupts }
    }
}

extension Sequence {
    /// The results of `transform` applied to each element in order, awaiting each.
    func asyncMap<Result>(_ transform: (Element) async throws -> Result) async rethrows -> [Result]
    {
        var results: [Result] = []
        for element in self { results.append(try await transform(element)) }
        return results
    }
}
