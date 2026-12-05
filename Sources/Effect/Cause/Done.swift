import CoreEffect

/// The failure that signals a producer finished normally, carrying its final value.
///
/// Queues fail their takers with `Done` once they have ended, and schedules fail with it when
/// they stop recurring. An erased `CoreEffect.Cause.Done` reads as a `Done<Value>` when its value
/// is a `Value`.
public struct Done<Value: Sendable>: Error, Sendable {
    /// The value the producer finished with.
    public let value: Value

    /// A done signal carrying `value`.
    public init(_ value: Value) {
        self.value = value
    }
}

extension Done where Value == Void {
    /// The done signal that carries no value.
    public static var empty: Done<Void> { Done(()) }
}

extension Done: ErasedFailureBridging {
    init?(erasedFailure: Any) {
        guard let done = try? unbox(erasedFailure, as: CoreEffect.Cause.Done.self),
            let value = try? done.value.unbox(as: Value.self)
        else { return nil }
        self.init(value)
    }
}
