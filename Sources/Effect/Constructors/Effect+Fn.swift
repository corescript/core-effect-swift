import CoreEffect

extension Effect {
    /// Returns a function whose effect runs in a span named `name`, annotated with the place
    /// `fn` is called; Effect's `Effect.fn`, for code that does not use `@EffectFn`.
    ///
    /// A failure that leaves the span carries it, so ``Cause/formattedDescription()`` shows
    /// where the function's effect was running.
    public static func fn<each Argument>(
        _ name: String,
        fileID: StaticString = #fileID,
        line: UInt = #line,
        _ body: @escaping @Sendable (repeat each Argument) -> Effect
    ) -> @Sendable (repeat each Argument) -> Effect {
        { (arguments: repeat each Argument) in
            Effect(
                raw: spanned(
                    body(repeat each arguments).raw,
                    name: name,
                    fileID: fileID,
                    line: line
                )
            )
        }
    }
}
