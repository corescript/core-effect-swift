import Foundation

/// A cron expression: the seconds, minutes, hours, days of the month, months and weekdays at
/// which it fires, in a time zone, as Effect's `Cron`.
///
/// An empty field matches every value. Days of the month and weekdays combine as Vixie cron
/// does: when both are restricted, a day matches if either does, unless one of them was written
/// with a leading `*` (such as `*/2`), in which case it must match both
/// (``requiresBothDays``).
public struct Cron: Sendable, Hashable {
    /// The seconds it fires at, 0–59, ascending; by default `[0]`.
    public let seconds: [Int]
    /// The minutes, 0–59, ascending; empty for every minute.
    public let minutes: [Int]
    /// The hours, 0–23, ascending; empty for every hour.
    public let hours: [Int]
    /// The days of the month, 1–31, ascending; empty for every day.
    public let days: [Int]
    /// The months, 1–12, ascending; empty for every month.
    public let months: [Int]
    /// The weekdays, 0–6 from Sunday, ascending; empty for every weekday.
    public let weekdays: [Int]
    /// Whether a day must match both ``days`` and ``weekdays`` rather than either.
    public let requiresBothDays: Bool
    /// The IANA identifier of the time zone the fields are read in; `nil` for the host's zone.
    public let timeZoneIdentifier: String?
    let zone: TimeZone?

    /// A cron firing at the given field values, each validated and sorted; weekday 7 is Sunday.
    ///
    /// Throws a ``CronParseError`` naming the first field with a value out of its range, or an
    /// unknown time zone.
    public init(
        seconds: [Int] = [0],
        minutes: [Int],
        hours: [Int],
        days: [Int],
        months: [Int],
        weekdays: [Int],
        requiresBothDays: Bool = false,
        timeZoneIdentifier: String? = nil
    ) throws(CronParseError) {
        self.seconds = try Cron.field("seconds", seconds, 0...59)
        self.minutes = try Cron.field("minutes", minutes, 0...59)
        self.hours = try Cron.field("hours", hours, 0...23)
        self.days = try Cron.field("days", days, 1...31)
        self.months = try Cron.field("months", months, 1...12)
        let weekdays = try Cron.field("weekdays", weekdays, 0...7)
        self.weekdays = Array(Set(weekdays.map { $0 == 7 ? 0 : $0 })).sorted()
        self.requiresBothDays = requiresBothDays
        self.timeZoneIdentifier = timeZoneIdentifier
        guard let identifier = timeZoneIdentifier else {
            zone = nil
            return
        }
        guard let zone = TimeZone(identifier: identifier) else {
            throw CronParseError(message: "Invalid time zone in cron expression", input: identifier)
        }
        self.zone = zone
    }

    private static func field(_ name: String, _ values: [Int], _ range: ClosedRange<Int>)
        throws(CronParseError) -> [Int]
    {
        guard values.allSatisfy(range.contains) else {
            throw CronParseError(
                message: "\(name) must contain only integers between "
                    + "\(range.lowerBound) and \(range.upperBound)",
                input: values.map(String.init).joined(separator: ",")
            )
        }
        return Array(Set(values)).sorted()
    }

    /// Whether the cron fires at the whole second containing `instant`.
    public func matches(_ instant: Instant) -> Bool {
        let wall = CivilTime(seconds: wallSeconds(of: instant.secondsSinceEpoch))
        let fields = [(seconds, wall.second), (minutes, wall.minute), (hours, wall.hour)]
        guard fields.allSatisfy({ $0.0.isEmpty || $0.0.contains($0.1) }) else { return false }
        guard months.isEmpty || months.contains(wall.month) else { return false }
        return matchesDay(wall)
    }

    func matchesDay(_ wall: CivilTime) -> Bool {
        let day = days.contains(wall.day)
        let weekday = weekdays.contains(wall.weekday)
        switch (days.isEmpty, weekdays.isEmpty) {
        case (true, true): return true
        case (false, true): return day
        case (true, false): return weekday
        case (false, false): return requiresBothDays ? day && weekday : day || weekday
        }
    }

    /// The time zone the fields are read in.
    var timeZone: TimeZone {
        zone ?? TimeZone.current
    }

    /// The wall-clock seconds, counted from 1970-01-01T00:00:00 on the cron's clock, at the
    /// epoch second `second`.
    func wallSeconds(of second: Int) -> Int {
        second + timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(second)))
    }
}

/// The failure to parse or build a ``Cron``.
public struct CronParseError: Error, Sendable, Equatable, CustomStringConvertible {
    /// What is wrong.
    public let message: String
    /// The text that was rejected.
    public let input: String

    /// A parse failure with `message` for `input`.
    public init(message: String, input: String) {
        self.message = message
        self.input = input
    }

    /// The message and the rejected input.
    public var description: String {
        "\(message): \(input)"
    }
}
