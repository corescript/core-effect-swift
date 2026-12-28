import Foundation

extension Cron {
    /// The first instant strictly after `instant`, on a whole second, at which the cron fires,
    /// or `nil` when it never fires, such as on February 31.
    ///
    /// The search runs on the cron's wall clock. A wall time that a daylight-saving gap skips
    /// resolves to the instant after the gap; a wall time that a fall-back repeats fires once,
    /// at its earlier occurrence, as Effect's default `onDstOverlap: "earlier"`.
    public func next(after instant: Instant) -> Instant? {
        let input = instant.secondsSinceEpoch
        var wall = CivilTime(seconds: wallSeconds(of: input + 1))
        var budget = 10_000
        while budget > 0 {
            budget -= 1
            if let moved = advance(wall) {
                wall = moved
                continue
            }
            let resolved = resolve(wall.seconds)
            guard resolved > input else {
                wall = CivilTime(seconds: wall.seconds + 1)
                budget += 1
                continue
            }
            return Instant(durationSinceEpoch: .seconds(resolved))
        }
        return nil
    }

    /// The wall time moved toward the next candidate when `wall` does not match, or `nil` when
    /// it does, as one step of Effect's search.
    private func advance(_ wall: CivilTime) -> CivilTime? {
        var wall = wall
        if let step = Cron.step(seconds, wall.second) {
            if step == nil {
                wall.minute += 1
                wall.second = first(seconds, 0)
            } else {
                wall.second = step!
            }
            return CivilTime(seconds: wall.seconds)
        }
        if let step = Cron.step(minutes, wall.minute) {
            if step == nil { wall.hour += 1 }
            wall.minute = step ?? first(minutes, 0)
            wall.second = first(seconds, 0)
            return CivilTime(seconds: wall.seconds)
        }
        if let step = Cron.step(hours, wall.hour) {
            if step == nil { wall.day += 1 }
            wall.hour = step ?? first(hours, 0)
            return startOfHour(wall)
        }
        if let moved = advanceDay(wall) { return moved }
        return advanceMonth(wall)
    }

    private func advanceDay(_ wall: CivilTime) -> CivilTime? {
        guard !days.isEmpty || !weekdays.isEmpty else { return nil }
        var wall = wall
        if requiresBothDays {
            guard !matchesDay(wall) else { return nil }
            wall.day += 1
            return startOfDay(wall)
        }
        var toWeekday = Int.max
        if !weekdays.isEmpty {
            let next = weekdays.first { $0 >= wall.weekday }
            toWeekday = next.map { $0 - wall.weekday } ?? 7 - wall.weekday + weekdays[0]
        }
        var toDay = Int.max
        if !days.isEmpty, toWeekday != 0 {
            let next = days.first { $0 >= wall.day }
            if let next, next <= wall.daysInMonth {
                toDay = next - wall.day
            } else {
                toDay = wall.daysInMonth - wall.day + days[0]
            }
        }
        let added = min(toWeekday, toDay)
        guard added != 0 else { return nil }
        wall.day += added
        return startOfDay(wall)
    }

    private func advanceMonth(_ wall: CivilTime) -> CivilTime? {
        guard let step = Cron.step(months, wall.month) else { return nil }
        var wall = wall
        if let month = step {
            wall.month = month
        } else {
            wall.year += 1
            wall.month = months[0]
        }
        wall.day = !days.isEmpty && weekdays.isEmpty ? days[0] : 1
        return startOfDay(wall)
    }

    /// `nil` when `value` is allowed (or the field is unrestricted), otherwise the next
    /// allowed value above it, or `.some(nil)` when none is left in this period.
    private static func step(_ field: [Int], _ value: Int) -> Int?? {
        guard !field.isEmpty, !field.contains(value) else { return nil }
        return .some(field.first { $0 > value })
    }

    private func first(_ field: [Int], _ unrestricted: Int) -> Int {
        field.first ?? unrestricted
    }

    private func startOfDay(_ wall: CivilTime) -> CivilTime {
        var wall = wall
        wall.hour = first(hours, 0)
        return startOfHour(wall)
    }

    private func startOfHour(_ wall: CivilTime) -> CivilTime {
        var wall = wall
        wall.minute = first(minutes, 0)
        wall.second = first(seconds, 0)
        return CivilTime(seconds: wall.seconds)
    }

    /// The epoch second at which the cron's clock reads the wall time `wall`: the earlier one
    /// when a fall-back repeats it, the one after the gap when a spring-forward skips it.
    private func resolve(_ wall: Int) -> Int {
        let zone = timeZone
        let offset: (Int) -> Int = {
            zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double($0)))
        }
        let before = offset(wall - 86_400)
        let after = offset(wall + 86_400)
        guard before != after else { return wall - before }
        let (early, late) = (wall - before, wall - after)
        let earlyValid = early + offset(early) == wall
        let lateValid = late + offset(late) == wall
        switch (earlyValid, lateValid) {
        case (true, true): return min(early, late)
        case (false, true): return late
        default: return early
        }
    }
}
