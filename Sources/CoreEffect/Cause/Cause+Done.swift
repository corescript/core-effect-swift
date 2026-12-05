extension Cause {
    /// The failure that signals a producer finished normally, as Effect's `Cause.Done`.
    ///
    /// A queue that has ended fails its takers with `Done`, and a schedule step fails with it when
    /// the schedule stops recurring. It carries an optional final value.
    public struct Done: Error, Sendable {
        /// The value the producer finished with; `()` when it finished with none.
        public let value: Box

        /// A done signal carrying `value`.
        public init(_ value: Any = ()) {
            self.value = Box(value)
        }
    }
}

extension Effect {
    /// An effect that fails with ``Cause/Done`` carrying `value`.
    public static func done(_ value: Any = ()) -> Effect {
        .fail(Cause.Done(value))
    }

    /// Whether `error` is a ``Cause/Done`` signal.
    public static func isDone(_ error: Any) -> Bool {
        error is Cause.Done
    }
}
