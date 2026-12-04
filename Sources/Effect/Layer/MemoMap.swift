import CoreEffect

/// The layers built so far for one layer graph, so that each layer builds once in it.
///
/// Every build of a layer graph uses a memo map: within it, a layer value builds once however
/// many dependents use it, and its resources stay alive until the last scope using it closes.
/// Building with a memo map of your own, through `Layer.build(_:in:memoMap:)`, shares the layers
/// it built across separate builds.
public final class MemoMap: Sendable {
    let raw: CoreEffect.MemoMap

    /// Creates an empty memo map.
    public init() {
        raw = CoreEffect.MemoMap()
    }

    init(raw: CoreEffect.MemoMap) {
        self.raw = raw
    }

    /// An effect that creates an empty memo map.
    public static func make() -> Effect<MemoMap, Never, NoRequirements> {
        .sync { MemoMap() }
    }
}
