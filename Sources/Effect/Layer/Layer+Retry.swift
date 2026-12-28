import CoreEffect

// `retry` mirrors `Effectful.retry(_:)`: the schedule is fed each typed failure of the build,
// and the overload whose schedule runs failing effects of its own is disfavored.

extension Layer {
    /// Returns a layer that builds this one again after each typed failure while `schedule`
    /// allows, feeding it the error and waiting its delays on the fiber's clock; when the
    /// schedule stops, the layer fails with the last error.
    ///
    /// Each attempt builds this layer anew rather than sharing the failed build, and a failed
    /// attempt releases what it acquired before the next begins; the layers it depends on stay
    /// shared. Defects and interruptions are never retried.
    public func retry<Output>(
        _ schedule: Schedule<Output, Failure, Never, NoRequirements>
    ) -> Layer {
        Layer(raw: raw.retry(schedule.raw))
    }

    /// Returns a layer that builds this one again after each typed failure while `schedule`
    /// allows, as the other `retry(_:)` does; a failure of the schedule's own effects ends the
    /// retries with that failure.
    @_disfavoredOverload
    public func retry<Output>(_ schedule: Schedule<Output, Failure, Failure, In>) -> Layer {
        Layer(raw: raw.retry(schedule.raw))
    }
}
