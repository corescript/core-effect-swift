import CoreEffect

/// A cron expression: the seconds, minutes, hours, days of the month, months and weekdays at
/// which it fires, in a time zone, as Effect's `Cron`.
///
/// An empty field matches every value. Days of the month and weekdays combine as Vixie cron
/// does: when both are restricted, a day matches if either does, unless one of them was written
/// with a leading `*` (such as `*/2`), in which case it must match both
/// (``requiresBothDays``).
public struct Cron: Sendable, Hashable {
    let raw: CoreEffect.Cron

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
        do {
            raw = try CoreEffect.Cron(
                seconds: seconds,
                minutes: minutes,
                hours: hours,
                days: days,
                months: months,
                weekdays: weekdays,
                requiresBothDays: requiresBothDays,
                timeZoneIdentifier: timeZoneIdentifier
            )
        } catch {
            throw CronParseError(raw: error)
        }
    }

    private init(raw: CoreEffect.Cron) {
        self.raw = raw
    }

    /// Parses a cron expression of five fields (minutes, hours, days of the month, months,
    /// weekdays) or six (seconds first), read in the time zone `timeZoneIdentifier`, or the
    /// host's when `nil`, as Effect's `Cron.parse`.
    ///
    /// Each field is `*` or a comma-separated list of values and `a-b` ranges, each optionally
    /// stepped with `/n`; months and weekdays accept three-letter English names, and weekday 7
    /// is Sunday.
    public static func parse(
        _ expression: String,
        timeZoneIdentifier: String? = nil
    ) throws(CronParseError) -> Cron {
        do {
            return Cron(raw: try .parse(expression, timeZoneIdentifier: timeZoneIdentifier))
        } catch {
            throw CronParseError(raw: error)
        }
    }

    /// The seconds it fires at, 0–59, ascending; by default `[0]`.
    public var seconds: [Int] { raw.seconds }
    /// The minutes, 0–59, ascending; empty for every minute.
    public var minutes: [Int] { raw.minutes }
    /// The hours, 0–23, ascending; empty for every hour.
    public var hours: [Int] { raw.hours }
    /// The days of the month, 1–31, ascending; empty for every day.
    public var days: [Int] { raw.days }
    /// The months, 1–12, ascending; empty for every month.
    public var months: [Int] { raw.months }
    /// The weekdays, 0–6 from Sunday, ascending; empty for every weekday.
    public var weekdays: [Int] { raw.weekdays }
    /// Whether a day must match both ``days`` and ``weekdays`` rather than either.
    public var requiresBothDays: Bool { raw.requiresBothDays }
    /// The IANA identifier of the time zone the fields are read in; `nil` for the host's zone.
    public var timeZoneIdentifier: String? { raw.timeZoneIdentifier }

    /// Whether the cron fires at the whole second containing `instant`.
    public func matches(_ instant: Instant) -> Bool {
        raw.matches(instant.raw)
    }

    /// The first instant strictly after `instant`, on a whole second, at which the cron fires,
    /// or `nil` when it never fires, such as on February 31.
    ///
    /// A wall time that a daylight-saving gap skips resolves to the instant after the gap; a
    /// wall time that a fall-back repeats fires once, at its earlier occurrence.
    public func next(after instant: Instant) -> Instant? {
        raw.next(after: instant.raw).map(Instant.init(raw:))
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

    init(raw: CoreEffect.CronParseError) {
        self.init(message: raw.message, input: raw.input)
    }

    /// The message and the rejected input.
    public var description: String {
        CoreEffect.CronParseError(message: message, input: input).description
    }
}

extension CronParseError: ErasedFailureBridging {
    init?(erasedFailure: Any) {
        guard let error = erasedFailure as? CoreEffect.CronParseError else { return nil }
        self.init(raw: error)
    }
}
