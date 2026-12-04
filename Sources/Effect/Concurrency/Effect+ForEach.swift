import CoreEffect

extension Effect {
    /// Runs the effect `body` builds for each item and succeeds with their values, in input
    /// order.
    public static func forEach<Items: Sequence, Body: Effectful>(
        _ items: Items,
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Items.Element) -> Body
    ) -> Effect
    where
        Items.Element: Sendable, Body.ScopeKind == Unscoped, Body.Success: Sendable,
        Success == [Body.Success], Failure == Body.Failure, Requirements == Body.Requirements
    {
        Effect(
            raw: RawEffect.forEach(items.map { $0 }, concurrency: concurrency.raw, rawBody(body))
                .map(typedArray(Body.Success.self))
        )
    }

    /// Runs the effect `body` builds for each item and succeeds with `()`.
    public static func forEachDiscarding<Items: Sequence, Body: Effectful>(
        _ items: Items,
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Items.Element) -> Body
    ) -> Effect
    where
        Items.Element: Sendable, Body.ScopeKind == Unscoped, Success == Void,
        Failure == Body.Failure, Requirements == Body.Requirements
    {
        Effect(
            raw: .forEachDiscarding(items.map { $0 }, concurrency: concurrency.raw, rawBody(body))
        )
    }

    /// Runs the effect `body` builds for each item, separating the values of those that
    /// succeeded from the typed failures of those that failed, each in input order; defects and
    /// interruptions still fail the whole.
    public static func partition<Items: Sequence, Body: Effectful>(
        _ items: Items,
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Items.Element) -> Body
    ) -> Effect
    where
        Items.Element: Sendable, Body.ScopeKind == Unscoped, Body.Success: Sendable,
        Success == ([Body.Success], [Body.Failure]), Failure == Never,
        Requirements == Body.Requirements
    {
        Effect(
            raw: RawEffect.partition(items.map { $0 }, concurrency: concurrency.raw, rawBody(body))
                .map { outcome in
                    let (values, failures) = try unbox(outcome, as: ([Any], [Any]).self)
                    return (
                        try values.map { try unbox($0, as: Body.Success.self) },
                        try failures.map { try unboxFailure($0, as: Body.Failure.self) }
                    )
                }
        )
    }

    /// Runs both effects at once and succeeds with the first success, interrupting the other;
    /// fails only when both fail, with both causes.
    public static func race<Left: Effectful, Right: Effectful>(_ left: Left, _ right: Right)
        -> Effect
    where
        Left.ScopeKind == Unscoped, Right.ScopeKind == Unscoped, Left.Success: Sendable,
        Success == Left.Success, Failure == Left.Failure, Requirements == Left.Requirements,
        Right.Success == Success, Right.Failure == Failure, Right.Requirements == Requirements
    {
        Effect(raw: RawEffect.race(left.eraseToCoreEffect(), right.eraseToCoreEffect()))
    }

    /// Runs every effect at once and succeeds with the first success, interrupting the rest;
    /// fails only when all fail, with all their causes.
    public static func raceAll<Effects: Sequence>(_ effects: Effects) -> Effect
    where
        Effects.Element: Effectful, Effects.Element.ScopeKind == Unscoped,
        Effects.Element.Success: Sendable, Success == Effects.Element.Success,
        Failure == Effects.Element.Failure, Requirements == Effects.Element.Requirements
    {
        Effect(raw: RawEffect.raceAll(effects.map { $0.eraseToCoreEffect() }))
    }

    /// Runs both effects at once and ends as the first of them to finish does, success or
    /// failure, interrupting the other.
    public static func raceFirst<Left: Effectful, Right: Effectful>(_ left: Left, _ right: Right)
        -> Effect
    where
        Left.ScopeKind == Unscoped, Right.ScopeKind == Unscoped, Left.Success: Sendable,
        Success == Left.Success, Failure == Left.Failure, Requirements == Left.Requirements,
        Right.Success == Success, Right.Failure == Failure, Right.Requirements == Requirements
    {
        Effect(raw: RawEffect.raceFirst(left.eraseToCoreEffect(), right.eraseToCoreEffect()))
    }
}

extension ScopedEffect {
    /// Runs the effect, scoped or not, that `body` builds for each item in the current scope and
    /// succeeds with their values, in input order.
    public static func forEach<Items: Sequence, Body: Effectful>(
        _ items: Items,
        concurrency: Concurrency = .sequential,
        _ body: @escaping @Sendable (Items.Element) -> Body
    ) -> ScopedEffect
    where
        Items.Element: Sendable, Body.Success: Sendable, Success == [Body.Success],
        Failure == Body.Failure, Requirements == Body.Requirements
    {
        ScopedEffect(
            raw: RawEffect.forEach(items.map { $0 }, concurrency: concurrency.raw, rawBody(body))
                .map(typedArray(Body.Success.self))
        )
    }
}

/// The erased body of a typed `forEach` over items of type `Item`.
func rawBody<Item: Sendable, Body: Effectful>(
    _ body: @escaping @Sendable (Item) -> Body
) -> @Sendable (Any, Int) throws -> RawEffect {
    { item, _ in body(try unbox(item, as: Item.self)).eraseToCoreEffect() }
}
