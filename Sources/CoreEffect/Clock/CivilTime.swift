/// A calendar date and time of day in the proleptic Gregorian calendar, with no time zone: the
/// fields of a wall clock.
///
/// It converts to and from a count of seconds since 1970-01-01T00:00:00 on the same wall clock,
/// in which form adding seconds, minutes, hours or days normalizes every field.
struct CivilTime: Equatable {
    var year: Int
    /// The month, from 1.
    var month: Int
    /// The day of the month, from 1.
    var day: Int
    var hour: Int
    var minute: Int
    var second: Int

    /// The wall-clock fields `seconds` seconds after 1970-01-01T00:00:00.
    init(seconds: Int) {
        let (days, secondOfDay) = seconds.floorDivided(by: 86_400)
        (year, month, day) = CivilTime.date(fromDays: days)
        hour = secondOfDay / 3600
        minute = secondOfDay % 3600 / 60
        second = secondOfDay % 60
    }

    /// The seconds since 1970-01-01T00:00:00 on the same wall clock.
    var seconds: Int {
        CivilTime.days(year: year, month: month, day: day) * 86_400 + hour * 3600 + minute * 60
            + second
    }

    /// The day of the week, 0 for Sunday.
    var weekday: Int {
        (CivilTime.days(year: year, month: month, day: day) + 4).floorDivided(by: 7).remainder
    }

    /// The number of days in the month.
    var daysInMonth: Int {
        CivilTime.daysIn(year: year, month: month)
    }

    static func daysIn(year: Int, month: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Days since 1970-01-01 of a date, after Howard Hinnant's `days_from_civil`.
    static func days(year: Int, month: Int, day: Int) -> Int {
        let year = month <= 2 ? year - 1 : year
        let era = year.floorDivided(by: 400).quotient
        let yearOfEra = year - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The date `days` days after 1970-01-01, after Howard Hinnant's `civil_from_days`.
    static func date(fromDays days: Int) -> (year: Int, month: Int, day: Int) {
        let shifted = days + 719_468
        let era = shifted.floorDivided(by: 146_097).quotient
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
    }
}

extension Int {
    /// The quotient rounded down and the remainder with the divisor's sign.
    func floorDivided(by divisor: Int) -> (quotient: Int, remainder: Int) {
        let (quotient, remainder) = quotientAndRemainder(dividingBy: divisor)
        return remainder < 0 ? (quotient - 1, remainder + divisor) : (quotient, remainder)
    }
}

extension Instant {
    /// The whole seconds since the epoch, rounded down.
    var secondsSinceEpoch: Int {
        Int(millisecondsSinceEpoch.floorDivided(by: 1000).quotient)
    }

    /// The instant in UTC as ISO 8601 with milliseconds, such as `2024-01-01T00:00:00.000Z`.
    var iso8601: String {
        let (seconds, millisecond) = millisecondsSinceEpoch.floorDivided(by: 1000)
        let time = CivilTime(seconds: seconds)
        func padded(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(padded(time.year, 4))-\(padded(time.month, 2))-\(padded(time.day, 2))T"
            + "\(padded(time.hour, 2)):\(padded(time.minute, 2)):\(padded(time.second, 2))."
            + "\(padded(millisecond, 3))Z"
    }
}
