import CoreEffect

/// A gate fibers wait at until it opens.
///
/// Opening the latch lets every waiting fiber through and keeps it open for later ones until it
/// is closed again; ``release`` lets the current waiters through without opening it. Waiting is
/// interruptible.
public final class Latch: Sendable {
    let raw: CoreEffect.Latch

    /// Creates a latch, closed unless `isOpen`.
    public init(isOpen: Bool = false) {
        raw = CoreEffect.Latch(isOpen: isOpen)
    }

    /// An effect that creates a latch, closed unless `isOpen`.
    public static func make(isOpen: Bool = false) -> Effect<Latch, Never, NoRequirements> {
        .sync { Latch(isOpen: isOpen) }
    }

    /// Whether the latch is open, read at once.
    public var isOpen: Bool { raw.isOpen }

    /// Opens the latch at once, letting every waiting fiber through; returns `false` if it was
    /// already open.
    public func openSync() -> Bool {
        raw.openSync()
    }

    /// An effect that opens the latch, as ``openSync()`` does, and succeeds with whether it was
    /// closed.
    public var open: Effect<Bool, Never, NoRequirements> {
        typed(raw.open, as: Bool.self)
    }

    /// Closes the latch at once, so that later waiters wait; returns `false` if it was already
    /// closed.
    public func closeSync() -> Bool {
        raw.closeSync()
    }

    /// An effect that closes the latch, as ``closeSync()`` does, and succeeds with whether it was
    /// open.
    public var close: Effect<Bool, Never, NoRequirements> {
        typed(raw.close, as: Bool.self)
    }

    /// An effect that lets the fibers waiting now through, leaving the latch closed, and succeeds
    /// with `true`; it succeeds with `false` when the latch is open.
    public var release: Effect<Bool, Never, NoRequirements> {
        typed(raw.release, as: Bool.self)
    }

    /// An effect that waits, interruptibly, until the latch opens or is released.
    public var wait: Effect<Void, Never, NoRequirements> {
        Effect(raw: raw.wait.asVoid)
    }

    /// Runs `effect` once the latch is open, waiting interruptibly until then.
    public func whenOpen<Body: Effectful>(
        _ effect: Body
    ) -> Effect<Body.Success, Body.Failure, Body.Requirements> where Body.ScopeKind == Unscoped {
        Effect(raw: raw.whenOpen(effect.eraseToCoreEffect()))
    }

    /// Runs the scoped `effect` once the latch is open, waiting interruptibly until then.
    public func whenOpen<Body: Effectful>(
        _ effect: Body
    ) -> ScopedEffect<Body.Success, Body.Failure, Body.Requirements>
    where Body.ScopeKind == Scoped {
        ScopedEffect(raw: raw.whenOpen(effect.eraseToCoreEffect()))
    }
}
