extension Effect {
    /// Runs this effect, then reruns it after each success as `schedule` allows, feeding each
    /// value to the schedule and sleeping for its delays on the fiber's clock; succeeds with the
    /// schedule's final output.
    ///
    /// The first failure, of the effect or of the schedule, ends the repetition. Each run sees
    /// the metadata of the step that led to it as ``Schedule/currentMetadata``.
    public func `repeat`(_ schedule: Schedule) -> Effect {
        let effect = self
        return schedule.toStepWithMetadata()
            .flatMap { pull in
                let pull = try Box(pull).unbox(as: Schedule.Pull.self)
                @Sendable func loop(_ value: Any) throws -> Effect {
                    Schedule.matchPull(
                        try pull(value),
                        onRecur: { metadata in effect.withMetadata(metadata).flatMap(loop) },
                        onDone: { output in .succeed(output) }
                    )
                }
                return effect.withMetadata(nil).flatMap(loop)
            }
    }

    /// Runs this effect, then reruns it up to `times` more times while it succeeds; succeeds
    /// with the last run's value.
    public func `repeat`(times: Int) -> Effect {
        `repeat`(Schedule.forever.passthrough().upTo(times: times))
    }

    /// Runs this effect, rerunning it after each typed failure as `schedule` allows, feeding
    /// each error to the schedule and sleeping for its delays on the fiber's clock.
    ///
    /// Succeeds as soon as a run does. When the schedule stops, fails with the last error.
    /// Defects and interruptions are never retried, and a failure of the schedule itself ends
    /// the retries with that failure.
    public func retry(_ schedule: Schedule) -> Effect {
        let effect = self
        return schedule.toStepWithMetadata()
            .flatMap { pull in
                let pull = try Box(pull).unbox(as: Schedule.Pull.self)
                @Sendable func attempt(_ metadata: Schedule.Metadata?) -> Effect {
                    effect.withMetadata(metadata)
                        .catch { error in
                            let error = Box(error)
                            return Schedule.matchPull(
                                try pull(error.value),
                                onRecur: { metadata in attempt(metadata) },
                                onDone: { _ in .fail(error.value) }
                            )
                        }
                }
                return attempt(nil)
            }
    }

    /// Runs this effect, retrying it up to `times` more times after typed failures; fails with
    /// the last error.
    public func retry(times: Int) -> Effect {
        retry(Schedule.forever.passthrough().upTo(times: times))
    }

    private func withMetadata(_ metadata: Schedule.Metadata?) -> Effect {
        guard let metadata else { return self }
        return locally(Schedule.currentMetadata, metadata)
    }
}

extension Schedule {
    /// Continues the pulled step `effect` with `onRecur` when it recurs and `onDone` when it
    /// stops; any other failure propagates.
    static func matchPull(
        _ effect: Effect,
        onRecur: @escaping @Sendable (Metadata) throws -> Effect,
        onDone: @escaping @Sendable (Any) throws -> Effect
    ) -> Effect {
        effect.foldCause(
            onFailure: { cause in
                guard let done = cause.done else { return .failCause(cause) }
                return try onDone(done.value.value)
            },
            onSuccess: { metadata in try onRecur(try Box(metadata).unbox(as: Metadata.self)) }
        )
    }
}
