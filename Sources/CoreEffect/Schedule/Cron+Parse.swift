extension Cron {
    /// Parses a cron expression of five fields (minutes, hours, days of the month, months,
    /// weekdays) or six (seconds first), read in the time zone `timeZoneIdentifier`, or the
    /// host's when `nil`, as Effect's `Cron.parse`.
    ///
    /// Each field is `*` or a comma-separated list of values and `a-b` ranges, each optionally
    /// stepped with `/n`; months and weekdays accept three-letter English names, and weekday 7
    /// is Sunday.
    public static func parse(_ expression: String, timeZoneIdentifier: String? = nil)
        throws(CronParseError) -> Cron
    {
        var segments = expression.split(whereSeparator: \.isWhitespace).map(String.init)
        guard segments.count == 5 || segments.count == 6 else {
            throw CronParseError(
                message: "Invalid number of segments in cron expression",
                input: expression
            )
        }
        if segments.count == 5 { segments.insert("0", at: 0) }
        let seconds = try Segment(segments[0], .seconds)
        let minutes = try Segment(segments[1], .minutes)
        let hours = try Segment(segments[2], .hours)
        let days = try Segment(segments[3], .days)
        let months = try Segment(segments[4], .months)
        let weekdays = try Segment(segments[5], .weekdays)
        return try Cron(
            seconds: seconds.values,
            minutes: minutes.values,
            hours: hours.values,
            days: days.values,
            months: months.values,
            weekdays: weekdays.values,
            requiresBothDays: (days.wildcard || weekdays.wildcard) && !days.values.isEmpty
                && !weekdays.values.isEmpty,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }
}

/// One parsed field of a cron expression.
private struct Segment {
    struct Options {
        let range: ClosedRange<Int>
        var aliases: [String: Int] = [:]

        static let seconds = Options(range: 0...59)
        static let minutes = Options(range: 0...59)
        static let hours = Options(range: 0...23)
        static let days = Options(range: 1...31)
        static let months = Options(
            range: 1...12,
            aliases: [
                "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
                "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
            ]
        )
        static let weekdays = Options(
            range: 0...7,
            aliases: ["sun": 0, "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6]
        )
    }

    /// The values, empty when the field matches everything.
    private(set) var values: [Int] = []
    /// Whether the field starts with `*`.
    let wildcard: Bool

    init(_ input: String, _ options: Options) throws(CronParseError) {
        let fields = input.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        let first = Segment.splitStep(fields[0])
        wildcard = first.raw == "*"
        var collected = Set<Int>()
        var collects = true
        for (index, field) in fields.enumerated() {
            let (raw, parsedStep) = index == 0 ? first : Segment.splitStep(field)
            let step = try Segment.validate(step: parsedStep, input, options)
            let stride = step ?? 1
            if index == 0, wildcard, stride == 1 { collects = false }
            if raw == "*" {
                if index == 0, stride == 1 { continue }
                let range = options.range
                collected.formUnion(
                    Swift.stride(from: range.lowerBound, through: range.upperBound, by: stride)
                )
                continue
            }
            let (left, right) = try Segment.range(raw, input, options)
            let upper = right ?? (step == nil ? left : options.range.upperBound)
            guard left <= upper else {
                throw CronParseError(message: "Invalid value range", input: input)
            }
            collected.formUnion(Swift.stride(from: left, through: upper, by: stride))
        }
        if collects { values = collected.sorted() }
    }

    private static func splitStep(_ field: String) -> (raw: String, step: Int??) {
        guard let separator = field.firstIndex(of: "/") else { return (field, nil) }
        let step = String(field[field.index(after: separator)...])
        return (String(field[..<separator]), .some(decimal(step)))
    }

    /// The step of a field, `nil` when it has none, once checked to be within range.
    private static func validate(step: Int??, _ input: String, _ options: Options)
        throws(CronParseError) -> Int?
    {
        guard case .some(let step) = step else { return nil }
        guard let step else {
            throw CronParseError(
                message: "Expected step value to be a positive integer",
                input: input
            )
        }
        guard step >= 1 else {
            throw CronParseError(message: "Expected step value to be greater than 0", input: input)
        }
        guard step <= options.range.upperBound else {
            throw CronParseError(
                message: "Expected step value to be less than or equal to "
                    + "\(options.range.upperBound)",
                input: input
            )
        }
        return step
    }

    private static func range(_ raw: String, _ input: String, _ options: Options)
        throws(CronParseError) -> (Int, Int?)
    {
        let bounds = raw.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let left = try value(String(bounds[0]), input, options)
        guard bounds.count == 2 else { return (left, nil) }
        return (left, try value(String(bounds[1]), input, options))
    }

    private static func value(_ text: String, _ input: String, _ options: Options)
        throws(CronParseError) -> Int
    {
        guard let value = options.aliases[text.lowercased()] ?? decimal(text) else {
            throw CronParseError(message: "Expected a positive integer", input: input)
        }
        guard options.range.contains(value) else {
            throw CronParseError(
                message: "Expected a value between \(options.range.lowerBound) and "
                    + "\(options.range.upperBound)",
                input: input
            )
        }
        return value
    }

    /// The value of a string of ASCII digits, and `nil` for anything else.
    private static func decimal(_ text: String) -> Int? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }
}
