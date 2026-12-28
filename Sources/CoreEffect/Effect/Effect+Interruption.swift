extension Effect {
    /// Runs this effect uninterruptibly: an interruption requested meanwhile takes effect when it
    /// ends.
    public var uninterruptible: Effect {
        Effect(.interruptibility(false), child: self)
    }

    /// Runs this effect interruptibly, even inside an uninterruptible region; an interruption
    /// already requested takes effect at once.
    public var interruptible: Effect {
        Effect(.interruptibility(true), child: self)
    }

    /// Runs the effect `body` builds uninterruptibly, passing it `restore`, which runs an effect
    /// with the interruptibility in force where the mask was entered.
    ///
    /// Inside an outer uninterruptible region `restore` therefore keeps an effect
    /// uninterruptible; only a mask entered interruptibly restores interruptibility.
    public static func uninterruptibleMask(
        _ body:
            @escaping @Sendable (_ restore: @escaping @Sendable (Effect) -> Effect) throws
            -> Effect
    ) -> Effect {
        Effect(.uninterruptibleMask(body))
    }

    /// Runs this effect on a detached fiber, so that interrupting the caller returns at once with
    /// the interruption while the effect finishes, or is interrupted, in the background.
    ///
    /// The interruption reaches the detached fiber without the caller waiting for it.
    public var disconnect: Effect {
        let effect = self
        return .uninterruptibleMask { restore in
            Effect(
                .withLoop { loop in
                    let callerID = loop.fiber.id
                    let fiber = loop.fork(
                        restore(effect),
                        options: ForkOptions(),
                        supervised: false
                    )
                    return restore(fiber.join).onInterrupt { _ in
                        fiber.interruptSync(as: callerID)
                        return .void
                    }
                }
            )
        }
    }
}
