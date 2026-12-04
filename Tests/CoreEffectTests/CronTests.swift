import CoreEffect
import CoreEffectTesting
import Foundation
import Testing

/// Ported from Effect 4.1.7 `packages/effect/test/Cron.test.ts` and `Schedule.test.ts`.
///
/// The cron cases of the schedule tests are here too. Local-time cases run in UTC, where
/// upstream used the host's zone.
@Suite("Cron")
struct CronTests {
    private static func instant(_ text: String) -> Instant {
        let formatter = ISO8601DateFormatter()
        let date = formatter.date(from: text)!
        return Instant(millisecondsSinceEpoch: Int(date.timeIntervalSince1970 * 1000))
    }

    private static func utc(_ expression: String) throws -> Cron {
        try Cron.parse(expression, timeZoneIdentifier: "UTC")
    }

    private static func make(
        seconds: [Int] = [0],
        minutes: [Int] = [],
        hours: [Int] = [],
        days: [Int] = [],
        months: [Int] = [],
        weekdays: [Int] = []
    ) throws -> Cron {
        try Cron(
            seconds: seconds,
            minutes: minutes,
            hours: hours,
            days: days,
            months: months,
            weekdays: weekdays
        )
    }

    @Test("parse")
    func parse() throws {
        #expect(
            try Cron.parse("0 4 8-14 * 0-6")
                == Self.make(minutes: [0], hours: [4], days: Array(8...14), weekdays: Array(0...6))
        )
        #expect(
            try Cron.parse("0 0 1,15 * 3")
                == Self.make(minutes: [0], hours: [0], days: [1, 15], weekdays: [3])
        )
        #expect(
            try Cron.parse("23 0-20/2 * * *")
                == Self.make(minutes: [23], hours: Array(stride(from: 0, through: 20, by: 2)))
        )
        #expect(try Cron.parse("5/15 * * * *") == Self.make(minutes: [5, 20, 35, 50]))
        let mondays = try Self.make(minutes: [0], hours: [0], days: Array(1...31), weekdays: [1])
        #expect(try Cron.parse("0 0 1/1 * 1") == mondays)
        #expect(try Cron.parse("0 0 1-31 * MON") == mondays)
        #expect(try Cron.parse("0 0 1-31/1 * MON") == mondays)
        let wildcardMondays = try Cron(
            minutes: [0],
            hours: [0],
            days: [],
            months: [],
            weekdays: [1]
        )
        #expect(try Cron.parse("0 0 */1 * 1") == wildcardMondays)
        let firsts = try Self.make(minutes: [0], hours: [0], days: [1], weekdays: Array(0...6))
        #expect(try Cron.parse("0 0 1 * 0-6") == firsts)
        #expect(try Cron.parse("0 0 1 * SUN-SAT") == firsts)
        #expect(
            try Cron.parse("0\t0\t*\t*\t7") == Self.make(minutes: [0], hours: [0], weekdays: [0])
        )
        #expect(try Cron.parse("42 5 0 * 8 *").seconds == [42])
    }

    @Test("parse rejects malformed fields with upstream's messages")
    func parseErrors() {
        let message: (String) -> String? = { expression in
            do {
                _ = try Cron.parse(expression)
                return nil
            } catch {
                return (error as? CronParseError)?.message
            }
        }
        #expect(message("") == "Invalid number of segments in cron expression")
        #expect(message("0/1,60 * * * *") == "Expected a value between 0 and 59")
        #expect(message("0 0 1/1,32 * *") == "Expected a value between 1 and 31")
        #expect(message("*/60 * * * *") == "Expected step value to be less than or equal to 59")
        #expect(message("*/0 * * * *") == "Expected step value to be greater than 0")
        #expect(message("5-1 * * * *") == "Invalid value range")
        for invalid in [
            "0,,5 * * * *", ",5 * * * *", "-5 * * * *", "0- * * * *", "1e1 * * * *",
            "0x10 * * * *", "+5 * * * *", "*/x * * * *",
        ] {
            #expect(message(invalid) != nil, "\(invalid)")
        }
        #expect(message("23 0-20/2 * * *") == nil)
        #expect(throws: CronParseError.self) {
            try Cron.parse("* * * * *", timeZoneIdentifier: "Mars/Olympus")
        }
    }

    @Test("make supports requiring both days and weekdays")
    func requiresBothDays() throws {
        let either = try Cron(
            minutes: [0],
            hours: [0],
            days: [1],
            months: [],
            weekdays: [1],
            timeZoneIdentifier: "UTC"
        )
        let both = try Cron(
            minutes: [0],
            hours: [0],
            days: [1],
            months: [],
            weekdays: [1],
            requiresBothDays: true,
            timeZoneIdentifier: "UTC"
        )
        #expect(either.matches(Self.instant("2024-01-08T00:00:00Z")))
        #expect(!both.matches(Self.instant("2024-01-08T00:00:00Z")))
        #expect(both.matches(Self.instant("2024-01-01T00:00:00Z")))
        #expect(either != both)
        #expect(
            either.next(after: Self.instant("2024-01-02T00:00:00Z"))
                == Self.instant("2024-01-08T00:00:00Z")
        )
        #expect(
            both.next(after: Self.instant("2024-01-02T00:00:00Z"))
                == Self.instant("2024-04-01T00:00:00Z")
        )
    }

    @Test("make validates field values and normalizes weekday 7")
    func makeValidates() throws {
        #expect(throws: CronParseError.self) { try Self.make(seconds: [60]) }
        #expect(throws: CronParseError.self) { try Self.make(minutes: [-1]) }
        #expect(throws: CronParseError.self) { try Self.make(hours: [24]) }
        #expect(throws: CronParseError.self) { try Self.make(days: [0]) }
        #expect(throws: CronParseError.self) { try Self.make(months: [13]) }
        #expect(throws: CronParseError.self) { try Self.make(weekdays: [8]) }
        let normalized = try Self.make(weekdays: [7])
        #expect(normalized.seconds == [0])
        #expect(normalized.weekdays == [0])
    }

    @Test("make treats weekday 7 as Sunday when matching and stepping")
    func weekdaySeven() throws {
        let cron = try Cron(
            minutes: [0],
            hours: [0],
            days: [],
            months: [],
            weekdays: [7],
            timeZoneIdentifier: "UTC"
        )
        #expect(cron.matches(Self.instant("2024-01-07T00:00:00Z")))
        #expect(!cron.matches(Self.instant("2024-01-08T00:00:00Z")))
        #expect(
            cron.next(after: Self.instant("2024-01-05T00:00:00Z"))
                == Self.instant("2024-01-07T00:00:00Z")
        )
    }

    @Test("match")
    func match() throws {
        let cases: [(String, String, Bool)] = [
            ("5 0 * 8 *", "2024-08-01T00:05:00Z", true),
            ("5 0 * 8 *", "2024-09-01T00:05:00Z", false),
            ("5 0 * 8 *", "2024-08-01T01:05:00Z", false),
            ("15 14 1 * *", "2024-02-01T14:15:00Z", true),
            ("15 14 1 * *", "2024-02-01T15:15:00Z", false),
            ("15 14 1 * *", "2024-02-02T14:15:00Z", false),
            ("23 0-20/2 * * 0", "2024-01-07T00:23:00Z", true),
            ("23 0-20/2 * * 0", "2024-01-07T03:23:00Z", false),
            ("23 0-20/2 * * 0", "2024-01-08T00:23:00Z", false),
            ("5 4 * * SUN", "2024-01-07T04:05:00Z", true),
            ("5 4 * * SUN", "2024-01-08T04:05:00Z", false),
            ("5 4 * * SUN", "2025-01-07T04:05:00Z", false),
            ("5 4 * DEC SUN", "2024-12-01T04:05:00Z", true),
            ("5 4 * DEC SUN", "2024-12-01T04:06:00Z", false),
            ("5 4 * DEC SUN", "2024-12-02T04:05:00Z", false),
            ("0 0 1/1 * 1", "2024-01-02T00:00:00Z", true),
            ("0 0 1-31 * 1", "2024-01-02T00:00:00Z", true),
            ("0 0 1 * SUN-SAT", "2024-01-02T00:00:00Z", true),
            ("0 0 * * 7", "2024-01-07T00:00:00Z", true),
            ("0 0 */2 * MON", "2024-01-03T00:00:00Z", false),
            ("0 0 */2 * MON", "2024-01-15T00:00:00Z", true),
            ("0 0 1-31/2 * MON", "2024-01-03T00:00:00Z", true),
            ("0 0 *,5 * MON", "2024-01-03T00:00:00Z", false),
            ("0 0 5,* * MON", "2024-01-03T00:00:00Z", true),
            ("42 5 0 * 8 *", "2024-08-01T00:05:42Z", true),
            ("42 5 0 * 8 *", "2024-09-01T00:05:42Z", false),
            ("42 5 0 * 8 *", "2024-08-01T01:05:42Z", false),
        ]
        for (expression, time, expected) in cases {
            #expect(
                try Self.utc(expression).matches(Self.instant(time)) == expected,
                "\(expression) at \(time)"
            )
        }
        let london = try Cron.parse("15 14 1 * *", timeZoneIdentifier: "Europe/London")
        #expect(london.matches(Self.instant("2024-06-01T13:15:00Z")))
        #expect(!london.matches(Self.instant("2024-06-01T14:15:00Z")))
    }

    @Test("next")
    func next() throws {
        let after = Self.instant("2024-01-04T16:21:00Z")
        let cases: [(String, String)] = [
            ("5 0 8 2 *", "2024-02-08T00:05:00Z"),
            ("15 14 1 * *", "2024-02-01T14:15:00Z"),
            ("23 0-20/2 * * 0", "2024-01-07T00:23:00Z"),
            ("5 4 * * SUN", "2024-01-07T04:05:00Z"),
            ("5 4 * DEC SUN", "2024-12-01T04:05:00Z"),
            ("30 5 0 8 2 *", "2024-02-08T00:05:30Z"),
        ]
        for (expression, expected) in cases {
            #expect(
                try Self.utc(expression).next(after: after) == Self.instant(expected),
                "\(expression)"
            )
        }
        let london = try Cron.parse("5 0 8 2 *", timeZoneIdentifier: "Europe/London")
        #expect(london.next(after: after) == Self.instant("2024-02-08T00:05:00Z"))
        let amsterdam = try Cron.parse("5 0 8 2 *", timeZoneIdentifier: "Europe/Amsterdam")
        #expect(amsterdam.next(after: after) == Self.instant("2024-02-07T23:05:00Z"))
    }

    @Test("next adheres to day-of-month and weekday semantics")
    func nextDaySemantics() throws {
        let after = Self.instant("2024-01-02T12:00:00Z")
        #expect(
            try Self.utc("0 0 */2 * MON").next(after: after) == Self.instant("2024-01-15T00:00:00Z")
        )
        #expect(
            try Self.utc("0 0 1-31/2 * MON").next(after: after)
                == Self.instant("2024-01-03T00:00:00Z")
        )
        #expect(
            try Self.utc("0 0 *,5 * MON").next(after: after) == Self.instant("2024-01-08T00:00:00Z")
        )
        #expect(
            try Self.utc("0 0 5,* * MON").next(after: after) == Self.instant("2024-01-03T00:00:00Z")
        )
    }

    @Test("next does not skip earlier days when the upcoming day is missing from the month")
    func nextMissingDay() throws {
        let cron = try Self.utc("0 0 1,16,31 * *")
        #expect(
            cron.next(after: Self.instant("2020-02-18T00:00:00Z"))
                == Self.instant("2020-03-01T00:00:00Z")
        )
        #expect(
            try Self.utc("0 0 */15 * *").next(after: Self.instant("2020-02-18T00:00:00Z"))
                == Self.instant("2020-03-01T00:00:00Z")
        )
        #expect(
            cron.next(after: Self.instant("2024-06-20T00:00:00Z"))
                == Self.instant("2024-07-01T00:00:00Z")
        )
    }

    @Test("next respects day-of-month or weekday constraints when entering a restricted month")
    func nextRestrictedMonth() throws {
        let after = Self.instant("2024-01-01T00:00:00Z")
        for expression in ["0 0 29 2 MON", "0 0 30 2 MON", "0 0 31 2 MON"] {
            #expect(
                try Self.utc(expression).next(after: after) == Self.instant("2024-02-05T00:00:00Z")
            )
        }
    }

    @Test("next finds no date for an impossible day and month")
    func nextImpossible() throws {
        #expect(try Self.utc("0 0 31 2 *").next(after: Self.instant("2024-01-01T00:00:00Z")) == nil)
    }

    @Test("handles leap years")
    func leapYears() throws {
        let cron = try Self.utc("0 0 29 2 *")
        #expect(cron.matches(Self.instant("2024-02-29T00:00:00Z")))
        #expect(!cron.matches(Self.instant("2025-03-01T00:00:00Z")))
        #expect(cron.matches(Self.instant("2028-02-29T00:00:00Z")))
        #expect(
            cron.next(after: Self.instant("2024-01-01T00:00:00Z"))
                == Self.instant("2024-02-29T00:00:00Z")
        )
        #expect(
            cron.next(after: Self.instant("2025-01-01T00:00:00Z"))
                == Self.instant("2028-02-29T00:00:00Z")
        )
    }

    @Test("handles transition into daylight savings time")
    func intoDaylightSaving() throws {
        let cron = try Cron.parse("30 * * * *", timeZoneIdentifier: "Europe/Berlin")
        let times = Self.sequence(cron, from: "2024-03-31T00:00:00+01:00", count: 4)
        #expect(
            times
                == [
                    "2024-03-31T00:30:00+01:00", "2024-03-31T01:30:00+01:00",
                    "2024-03-31T03:30:00+02:00", "2024-03-31T04:30:00+02:00",
                ].map(Self.instant)
        )
    }

    @Test("handles transition out of daylight savings time")
    func outOfDaylightSaving() throws {
        let cron = try Cron.parse("30 * * * *", timeZoneIdentifier: "Europe/Berlin")
        let times = Self.sequence(cron, from: "2024-10-27T00:00:00+02:00", count: 5)
        #expect(
            times
                == [
                    "2024-10-27T00:30:00+02:00", "2024-10-27T01:30:00+02:00",
                    "2024-10-27T02:30:00+02:00", "2024-10-27T03:30:00+01:00",
                    "2024-10-27T04:30:00+01:00",
                ].map(Self.instant)
        )
    }

    @Test("next skips the repeated hour when starting in the second DST fold hour")
    func secondFoldHour() throws {
        let cron = try Cron.parse("30 * * * *", timeZoneIdentifier: "Europe/Berlin")
        #expect(
            cron.next(after: Self.instant("2024-10-27T02:15:00+01:00"))
                == Self.instant("2024-10-27T03:30:00+01:00")
        )
    }

    @Test("next skips the repeated interval when starting in a three-hour fold")
    func threeHourFold() throws {
        let cron = try Cron.parse("* * * * * *", timeZoneIdentifier: "Antarctica/Casey")
        #expect(
            cron.next(after: Self.instant("2023-03-09T00:00:00+08:00"))
                == Self.instant("2023-03-09T03:00:00+08:00")
        )
    }

    @Test("handles utc timezone")
    func utcSequence() throws {
        let times = Self.sequence(
            try Self.utc("30 * * * *"),
            from: "2024-10-27T00:00:00Z",
            count: 4
        )
        #expect(
            times
                == [
                    "2024-10-27T00:30:00Z", "2024-10-27T01:30:00Z", "2024-10-27T02:30:00Z",
                    "2024-10-27T03:30:00Z",
                ].map(Self.instant)
        )
    }

    private static func sequence(_ cron: Cron, from start: String, count: Int) -> [Instant] {
        var times: [Instant] = []
        var current = instant(start)
        for _ in 0..<count {
            guard let next = cron.next(after: current) else { break }
            times.append(next)
            current = next
        }
        return times
    }

    @Test("Schedule.cron - should recur on interval matching cron expression")
    func scheduleEverySecondMinute() async throws {
        let start = Self.instant("2024-01-01T00:00:35Z")
        let times = try await Self.fireTimes(
            .cron("*/2 * * * *", timeZoneIdentifier: "UTC"),
            from: start,
            count: 4
        )
        #expect(
            times
                == [
                    "2024-01-01T00:02:00Z", "2024-01-01T00:04:00Z", "2024-01-01T00:06:00Z",
                    "2024-01-01T00:08:00Z",
                ].map(Self.instant)
        )
    }

    @Test("Schedule.cron - should recur on interval matching cron expression (second granularity)")
    func scheduleEveryThirdSecond() async throws {
        let start = Self.instant("2024-01-01T00:00:00Z")
        let times = try await Self.fireTimes(
            .cron("*/3 * * * * *", timeZoneIdentifier: "UTC"),
            from: start,
            count: 10
        )
        #expect(times == (1...10).map { start.advanced(by: .seconds(3 * $0)) })
    }

    @Test("Schedule.cron - should recur at time matching cron expression")
    func scheduleDaysOrWeekdays() async throws {
        let times = try await Self.fireTimes(
            .cron("30 4 5,15 * WED", timeZoneIdentifier: "UTC"),
            from: Self.instant("2024-01-01T00:00:00Z"),
            count: 6
        )
        #expect(
            times
                == [
                    "2024-01-03T04:30:00Z", "2024-01-05T04:30:00Z", "2024-01-10T04:30:00Z",
                    "2024-01-15T04:30:00Z", "2024-01-17T04:30:00Z", "2024-01-24T04:30:00Z",
                ].map(Self.instant)
        )
    }

    @Test("Schedule.cron - an invalid expression fails the schedule")
    func scheduleInvalidExpression() async {
        let exit = await runTestExit(Effect.void.repeat(.cron("not a cron")))
        #expect(exit.cause?.firstError is CronParseError)
    }

    /// The times at which `schedule` fires for `count` inputs, starting at `start`.
    private static func fireTimes(_ schedule: Schedule, from start: Instant, count: Int)
        async throws -> [Instant]
    {
        let delays = try await runDelays(schedule, count: count, from: start)
        var times: [Instant] = []
        var current = start
        for delay in delays {
            current = current.advanced(by: delay)
            times.append(current)
        }
        return times
    }
}
