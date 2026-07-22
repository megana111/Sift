import Testing
import Foundation
@testable import Sift

struct RelativeDateParserTests {
    let tz = TimeZone(identifier: "America/Los_Angeles")!
    // Monday Jul 20, 2026 12:00 LA
    let reference: Date = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return cal.date(from: DateComponents(year: 2026, month: 7, day: 20, hour: 12))!
    }()

    @Test func parsesTomorrow() {
        let result = RelativeDateParser.parse(in: "Due tomorrow", referenceDate: reference, timeZone: tz)
        #expect(result != nil)
        #expect(result?.isInferred == true)
        let day = Calendar.current.dateComponents(in: tz, from: result!.date).day
        #expect(day == 21)
    }

    @Test func parsesFriday() {
        let result = RelativeDateParser.parse(
            in: "Scholarship applications close Friday!",
            referenceDate: reference,
            timeZone: tz
        )
        #expect(result != nil)
        #expect(result?.matchedText.lowercased().contains("friday") == true)
    }

    @Test func parsesInTwoWeeks() {
        let result = RelativeDateParser.parse(in: "closes in 2 weeks", referenceDate: reference, timeZone: tz)
        #expect(result != nil)
    }
}
