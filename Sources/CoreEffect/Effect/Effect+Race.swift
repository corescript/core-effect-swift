extension Effect {
    /// Runs both effects at once and succeeds with the first success, interrupting the other;
    /// fails only when both fail, with both causes.
    public static func race(_ left: Effect, _ right: Effect) -> Effect {
        raceAll([left, right])
    }

    /// Runs every effect at once and succeeds with the first success, interrupting the rest;
    /// fails only when all fail, with all their causes.
    ///
    /// The race ends only once every loser has finished being interrupted.
    public static func raceAll(_ effects: [Effect]) -> Effect {
        RaceRun.effect(effects, firstExitWins: false)
    }

    /// Runs both effects at once and ends as the first of them to finish does, success or
    /// failure, interrupting the other.
    public static func raceFirst(_ left: Effect, _ right: Effect) -> Effect {
        RaceRun.effect([left, right], firstExitWins: true)
    }
}
