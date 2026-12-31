import Testing
import Foundation
@testable import Sift

/// Reference "now": Tuesday January 5, 2027, noon in New York.
struct OCROnlyExtractionTests {
    private let calendar = DateFormatters.calendar(in: TimeZone(identifier: "America/New_York")!)

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func parse(_ text: String) -> Date? {
        RelativeDateParser.parse(in: text, referenceDate: date(2027, 1, 5, 12), timeZone: calendar.timeZone)?.date
    }

    private func item(_ text: String, _ type: SourceType = .screenshot) async throws -> AIExtractedItem? {
        let input = ProcessingInput(
            ocrText: text, sourceType: type, timezone: calendar.timeZone, currentDate: date(2027, 1, 5, 12)
        )
        return try await OCROnlyProcessingService().analyze(input: input).items.first
    }

    // MARK: Dates

    @Test(arguments: [
        "Applications due January 20, 2027", "Due Jan 20", "due jan. 20th", "20 January 2027", "Closes 20th of January",
        "1/20/2027", "20/1/2027", "1/20/27", "due 1/20", "2027-01-20", "Wednesday, January 20", "Deadline:\nJanuary 20,2027"
    ])
    func readsWrittenOutDates(text: String) {
        #expect(parse(text) == date(2027, 1, 20))
    }

    @Test(arguments: ["January 20, 2027 at 5 PM", "Jan 20, 5:00pm", "due 1/20/2027 by 5 p.m."])
    func keepsTimeAfterDate(text: String) {
        #expect(parse(text) == date(2027, 1, 20, 17))
    }

    @Test func prefersDateAfterDeadlineWord() {
        #expect(parse("Opens January 10, 2027. Closes January 20, 2027.") == date(2027, 1, 20))
        #expect(parse("Posted January 2, 2027\nReply by January 20") == date(2027, 1, 20))
    }

    @Test func pastDateWithoutDeadlineWordIsIgnored() {
        #expect(parse("Posted January 2, 2027") == nil)
        #expect(parse("Posted January 2, 2027. Due tomorrow.") == date(2027, 1, 6))
    }

    @Test func missingYearUsesNearestSensibleOne() {
        #expect(parse("Due March 3") == date(2027, 3, 3))
        #expect(parse("Due December 20") == date(2026, 12, 20))
        #expect(parse("Due September 9") == date(2027, 9, 9))
    }

    @Test(arguments: [
        "Add 1/2 cup sugar", "You may 10 times", "February 30, 2027", "13/13/2027", "January 2027", "Call 555-01-2027",
        "Version 1.20.2027", "Order 100"
    ])
    func ignoresThingsThatAreNotDates(text: String) {
        #expect(parse(text) == nil)
    }

    @Test func relativePhrasesStillWork() {
        #expect(parse("Due tomorrow") == date(2027, 1, 6))
        #expect(parse("closes in 2 weeks") == date(2027, 1, 19))
        #expect(parse("Sign-up closes Friday") == date(2027, 1, 8))
    }

    // MARK: Titles

    @Test(arguments: ["9:41", "9:41 AM", "9:41\n5G\n87%", "9:41 LTE 87", "9:41\n...\n87"])
    func skipsStatusBarInImages(statusBar: String) async throws {
        let item = try await item(statusBar + "\nMaple Street Book Fair\nMaple Hall, Room 4")
        #expect(item?.title == "Maple Street Book Fair")
        #expect(item?.summaryText == "Maple Hall, Room 4")
    }

    @Test func keepsRealFirstLines() async throws {
        #expect(try await item("$500 grant\nApply now")?.title == "$500 grant")
        #expect(try await item("9:41", .screenshot)?.title == "9:41")
        #expect(try await item("7:30\nDinner with Sam", .sharedText)?.title == "7:30")
    }

    @Test func datedScreenshotBecomesReviewableDraft() async throws {
        let item = try #require(try await item("Garden Club Grant\nApplications due January 20, 2027\nAwards up to $500"))
        #expect(item.title == "Garden Club Grant")
        #expect(item.dueDate.flatMap(DateFormatters.parseFlexibleISO) == date(2027, 1, 20))
        #expect(item.requiresDateConfirmation == true)
        #expect(item.suggestedCollectionNames?.isEmpty != false)
    }
}
