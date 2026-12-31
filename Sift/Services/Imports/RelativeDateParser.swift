import Foundation

nonisolated struct RelativeDateParseResult: Sendable, Equatable {
    var date: Date
    var matchedText: String
    var originalPhrase: String
    var isInferred: Bool
    var confidence: Double

    init(date: Date, matchedText: String, isInferred: Bool = true, confidence: Double = 0.7) {
        self.date = date
        self.matchedText = matchedText
        self.originalPhrase = matchedText
        self.isInferred = isInferred
        self.confidence = confidence
    }
}

/// Parses calendar and relative dates in free text using a reference date and timezone (defaults to the device's).
nonisolated enum RelativeDateParser {
    static func parse(
        in text: String,
        reference: Date = .now,
        timeZone: TimeZone = .current
    ) -> RelativeDateParseResult? {
        parse(in: text, referenceDate: reference, timeZone: timeZone)
    }

    static func parse(
        in text: String,
        referenceDate: Date,
        timeZone: TimeZone = .current
    ) -> RelativeDateParseResult? {
        // "Friday, January 22" means that date, not the coming Friday.
        if let explicit = CalendarDateParser.parse(in: text, referenceDate: referenceDate, timeZone: timeZone) {
            return explicit
        }

        let lowered = text.lowercased()
        let calendar = DateFormatters.calendar(in: timeZone)

        if let range = lowered.range(of: #"\bin\s+(\d+)\s+weeks?\b"#, options: .regularExpression) {
            let snippet = String(lowered[range])
            if let number = Int(snippet.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()),
               let date = calendar.date(byAdding: .weekOfYear, value: number, to: referenceDate) {
                return RelativeDateParseResult(
                    date: startOfDay(date, calendar: calendar),
                    matchedText: snippet,
                    confidence: 0.75
                )
            }
        }

        if let range = lowered.range(of: #"\bin\s+(\d+)\s+days?\b"#, options: .regularExpression) {
            let snippet = String(lowered[range])
            if let number = Int(snippet.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()),
               let date = calendar.date(byAdding: .day, value: number, to: referenceDate) {
                return RelativeDateParseResult(
                    date: startOfDay(date, calendar: calendar),
                    matchedText: snippet,
                    confidence: 0.8
                )
            }
        }

        if lowered.contains("tomorrow") {
            if let date = calendar.date(byAdding: .day, value: 1, to: referenceDate) {
                return RelativeDateParseResult(
                    date: startOfDay(date, calendar: calendar),
                    matchedText: "tomorrow",
                    confidence: 0.9
                )
            }
        }

        if lowered.contains("tonight") {
            var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
            components.hour = 20
            components.minute = 0
            if let date = calendar.date(from: components) {
                return RelativeDateParseResult(date: date, matchedText: "tonight", confidence: 0.85)
            }
        }

        if lowered.contains("next month") {
            if let date = calendar.date(byAdding: .month, value: 1, to: referenceDate) {
                let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
                return RelativeDateParseResult(date: start, matchedText: "next month", confidence: 0.65)
            }
        }

        let weekdays: [(String, Int)] = [
            ("sunday", 1), ("monday", 2), ("tuesday", 3), ("wednesday", 4),
            ("thursday", 5), ("friday", 6), ("saturday", 7)
        ]
        for (name, weekday) in weekdays {
            if lowered.contains(name) {
                let date = nextWeekday(weekday, from: referenceDate, timeZone: timeZone)
                return RelativeDateParseResult(
                    date: startOfDay(date, calendar: calendar),
                    matchedText: name,
                    confidence: 0.7
                )
            }
        }

        return nil
    }

    /// `weekday` uses Calendar weekday values: 1 = Sunday … 7 = Saturday.
    static func nextWeekday(
        _ weekday: Int,
        from reference: Date,
        timeZone: TimeZone = .current
    ) -> Date {
        let calendar = DateFormatters.calendar(in: timeZone)
        let current = calendar.component(.weekday, from: reference)
        var delta = weekday - current
        if delta <= 0 { delta += 7 }
        let date = calendar.date(byAdding: .day, value: delta, to: reference) ?? reference
        return startOfDay(date, calendar: calendar)
    }

    private static func startOfDay(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }
}
