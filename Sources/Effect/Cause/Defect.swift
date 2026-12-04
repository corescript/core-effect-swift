import CoreEffect

/// An unexpected failure: an error thrown where the program did not expect one, an explicit
/// ``Effect/die(_:)``, or a runtime defect such as a `TypeMismatchDefect`.
///
/// Typed recovery (`catch`, `orElse`) never sees a defect; ``Effectful/catchDefect(_:)`` and
/// ``Effectful/catchCause(_:)`` do.
public struct Defect: Error, Sendable, CustomStringConvertible {
    let box: Box

    init(box: Box) {
        self.box = box
    }

    /// Wraps `error` as a defect.
    public init(_ error: any Error) {
        box = Box(erasedDefect(error))
    }

    /// The defect value: usually an error, but erased code may die with any value.
    public var value: Any { box.value }

    /// The defect value's description.
    public var description: String { String(describing: box.value) }
}
