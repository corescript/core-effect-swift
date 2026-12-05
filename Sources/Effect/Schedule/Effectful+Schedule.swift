import CoreEffect

// `repeat` and `retry` take a schedule that runs no failing effects and needs no services, the
// usual case, or one that fails and needs exactly what the effect does (disfavored); Swift has
// no union to combine two different failure or requirement types into.

extension Effectful {
    func rawRepeat<Output>(_ schedule: CoreEffect.Schedule, as _: Output.Type) -> RawEffect {
        eraseToCoreEffect().repeat(schedule).map { try unbox($0, as: Output.self) }
    }
}

extension Effectful where ScopeKind == Unscoped {
    /// Runs the effect, then reruns it after each success as `schedule` allows, feeding each
    /// value to the schedule and sleeping for its delays on the fiber's clock; succeeds with the
    /// schedule's final output.
    ///
    /// The first failure ends the repetition.
    public func `repeat`<Output>(
        _ schedule: Schedule<Output, Success, Never, NoRequirements>
    ) -> Effect<Output, Failure, Requirements> {
        Effect(raw: rawRepeat(schedule.raw, as: Output.self))
    }

    /// Runs the effect, then reruns it after each success as `schedule` allows; the schedule's
    /// own effects fail and need what the effect does.
    @_disfavoredOverload
    public func `repeat`<Output>(
        _ schedule: Schedule<Output, Success, Failure, Requirements>
    ) -> Effect<Output, Failure, Requirements> {
        Effect(raw: rawRepeat(schedule.raw, as: Output.self))
    }

    /// Runs the effect, then reruns it up to `times` more times while it succeeds; succeeds with
    /// the last run's value.
    public func `repeat`(times: Int) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().repeat(times: times))
    }

    /// Runs the effect, rerunning it after each typed failure as `schedule` allows, feeding each
    /// error to the schedule and sleeping for its delays on the fiber's clock.
    ///
    /// Succeeds as soon as a run does; when the schedule stops, fails with the last error.
    /// Defects and interruptions are never retried.
    public func retry<Output>(
        _ schedule: Schedule<Output, Failure, Never, NoRequirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().retry(schedule.raw))
    }

    /// Runs the effect, rerunning it after each typed failure as `schedule` allows; a failure of
    /// the schedule's own effects ends the retries with that failure.
    @_disfavoredOverload
    public func retry<Output>(
        _ schedule: Schedule<Output, Failure, Failure, Requirements>
    ) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().retry(schedule.raw))
    }

    /// Runs the effect, retrying it up to `times` more times after typed failures; fails with
    /// the last error.
    public func retry(times: Int) -> Effect<Success, Failure, Requirements> {
        Effect(raw: eraseToCoreEffect().retry(times: times))
    }
}

extension Effectful where ScopeKind == Scoped {
    /// Runs the scoped effect, then reruns it after each success as `schedule` allows;
    /// succeeds with the schedule's final output.
    public func `repeat`<Output>(
        _ schedule: Schedule<Output, Success, Never, NoRequirements>
    ) -> ScopedEffect<Output, Failure, Requirements> {
        ScopedEffect(raw: rawRepeat(schedule.raw, as: Output.self))
    }

    /// Runs the scoped effect, then reruns it after each success as `schedule` allows; the
    /// schedule's own effects fail and need what the effect does.
    @_disfavoredOverload
    public func `repeat`<Output>(
        _ schedule: Schedule<Output, Success, Failure, Requirements>
    ) -> ScopedEffect<Output, Failure, Requirements> {
        ScopedEffect(raw: rawRepeat(schedule.raw, as: Output.self))
    }

    /// Runs the scoped effect, then reruns it up to `times` more times while it succeeds.
    public func `repeat`(times: Int) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().repeat(times: times))
    }

    /// Runs the scoped effect, rerunning it after each typed failure as `schedule` allows.
    public func retry<Output>(
        _ schedule: Schedule<Output, Failure, Never, NoRequirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().retry(schedule.raw))
    }

    /// Runs the scoped effect, rerunning it after each typed failure as `schedule` allows; the
    /// schedule's own effects fail and need what the effect does.
    @_disfavoredOverload
    public func retry<Output>(
        _ schedule: Schedule<Output, Failure, Failure, Requirements>
    ) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().retry(schedule.raw))
    }

    /// Runs the scoped effect, retrying it up to `times` more times after typed failures.
    public func retry(times: Int) -> ScopedEffect<Success, Failure, Requirements> {
        ScopedEffect(raw: eraseToCoreEffect().retry(times: times))
    }
}
