import Foundation

/// Finds written-out calendar dates such as "January 20, 2027", "20 Jan", "1/20/2027" or "2027-01-20",
/// with an optional time straight after ("Jan 20 at 5 PM").
nonisolated enum CalendarDateParser {
    static func parse(in text: String, referenceDate: Date, timeZone: TimeZone = .current) -> RelativeDateParseResult? {
        let calendar = DateFormatters.calendar(in: timeZone)
        let today = calendar.startOfDay(for: referenceDate)
        let candidates = candidates(in: text, today: today, calendar: calendar)

        // A date introduced by "due", "closes" etc. wins, even if it has passed. Otherwise take the first one
        // still ahead, so "Posted January 2" is not mistaken for a deadline.
        let best = candidates.first(where: \.followsDeadlineWord)
            ?? candidates.first { $0.date >= today && !$0.needsDeadlineWord }
        guard let best else { return nil }
        return RelativeDateParseResult(
            date: best.date,
            matchedText: best.text,
            isInferred: !best.hasYear,
            confidence: best.hasYear ? 0.9 : 0.75
        )
    }

    private struct Candidate {
        var date: Date
        var text: String
        var location: Int
        var hasYear: Bool
        var followsDeadlineWord: Bool
        /// "1/2" could be a fraction, so it only counts as a date after a deadline word.
        var needsDeadlineWord: Bool
    }

    private static let month = #"(?<month>jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?"#
    private static let day = #"(?<day>\d{1,2})(?:st|nd|rd|th)?\b"#
    private static let year = #"(?:(?:,\s*|\s+)(?<year>20\d{2})\b)?"#
    private static let time = #"(?:[,\s]+(?:(?:at|by|@)\s*)?(?<hour>\d{1,2})(?::(?<minute>\d{2}))?\s*(?<half>[ap])\.?m\b)?"#

    private static let monthFirst = regex(#"\b"# + month + #"\s*"# + day + year + time)
    private static let dayFirst = regex(#"(?<![\d:/.,$-])"# + day + #"\s+(?:of\s+)?"# + month + year + time)
    private static let numeric = regex(#"(?<![\d/.-])(?<month>\d{1,2})/(?<day>\d{1,2})(?:/(?<year>20\d{2}|\d{2}))?(?![\d/])"# + time)
    private static let iso = regex(#"\b(?<year>20\d{2})-(?<month>\d{2})-(?<day>\d{2})\b"# + time)
    private static let deadlineWord = regex(#"\b(?:due|deadline|by|before|until|closes?|closing|ends?|expires?|submit|apply)\b"#)

    private static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are constants covered by tests.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func candidates(in text: String, today: Date, calendar: Calendar) -> [Candidate] {
        let source = text as NSString
        let everything = NSRange(location: 0, length: source.length)

        return [monthFirst, dayFirst, numeric, iso]
            .flatMap { pattern in
                pattern.matches(in: text, range: everything).compactMap { match -> Candidate? in
                    func group(_ name: String) -> String? {
                        let range = match.range(withName: name)
                        return range.location == NSNotFound ? nil : source.substring(with: range)
                    }
                    guard let monthText = group("month"), var day = group("day").flatMap({ Int($0) }) else { return nil }
                    // "you may 10 times" is not a date.
                    if monthText == "may" { return nil }

                    var month: Int
                    if let number = Int(monthText) {
                        month = number
                    } else if let index = monthNames.firstIndex(of: String(monthText.lowercased().prefix(3))) {
                        month = index + 1
                    } else {
                        return nil
                    }
                    // 20/1/2027 can only be day first.
                    if pattern === numeric, month > 12, day <= 12 { swap(&month, &day) }

                    let year = group("year").flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
                    guard var date = resolve(year: year, month: month, day: day, today: today, calendar: calendar) else {
                        return nil
                    }
                    if let hour = group("hour").flatMap({ Int($0) }), (1...12).contains(hour) {
                        let minute = group("minute").flatMap { Int($0) } ?? 0
                        let hour24 = hour % 12 + (group("half")?.lowercased() == "p" ? 12 : 0)
                        date = calendar.date(bySettingHour: hour24, minute: minute, second: 0, of: date) ?? date
                    }

                    let start = max(0, match.range.location - 40)
                    let before = NSRange(location: start, length: match.range.location - start)
                    return Candidate(
                        date: date,
                        text: source.substring(with: match.range),
                        location: match.range.location,
                        hasYear: year != nil,
                        followsDeadlineWord: deadlineWord.firstMatch(in: text, range: before) != nil,
                        needsDeadlineWord: pattern === numeric && year == nil
                    )
                }
            }
            .sorted { $0.location < $1.location }
    }

    /// Without a year, picks the next occurrence, unless the date passed within the last 60 days:
    /// "December 20" read on December 31 almost certainly means the one just gone.
    private static func resolve(year: Int?, month: Int, day: Int, today: Date, calendar: Calendar) -> Date? {
        func date(in year: Int) -> Date? {
            let components = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: components),
                  calendar.dateComponents([.year, .month, .day], from: date) == components else { return nil }
            return date
        }
        if let year { return date(in: year) }

        let currentYear = calendar.component(.year, from: today)
        guard let earliest = calendar.date(byAdding: .day, value: -60, to: today) else { return nil }
        // Up to four years ahead, for February 29.
        return ((currentYear - 1)...(currentYear + 4)).lazy.compactMap(date(in:)).first { $0 >= earliest }
    }
}
