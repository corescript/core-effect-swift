extension Schedule {
    /// Recurs forever, waiting until `cron` next fires after each input; outputs the delay.
    ///
    /// The schedule stops when the cron never fires again.
    public static func cron(_ cron: Cron) -> Schedule {
        fromStep(
            .succeed(
                { now, _ in
                    guard let next = cron.next(after: now) else { return .done(Duration.zero) }
                    let delay = now.duration(to: next)
                    return recur(delay, after: delay)
                } as Step
            )
        )
    }

    /// Recurs on the cron expression `expression` read in the time zone `timeZoneIdentifier`,
    /// the host's when `nil`, as ``cron(_:)-(Cron)`` does.
    ///
    /// An invalid expression fails the schedule's first step with a ``CronParseError``.
    public static func cron(_ expression: String, timeZoneIdentifier: String? = nil) -> Schedule {
        fromStep(
            Effect.try { try Cron.parse(expression, timeZoneIdentifier: timeZoneIdentifier) }
                .flatMap { parsed in cron(parsed as! Cron).toStep() }
        )
    }
}
