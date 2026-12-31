import Testing
import Foundation
@testable import Sift

@MainActor
struct ReviewFlowTests {
    private let importA = UUID()
    private let importB = UUID()

    private func draft(_ source: UUID, minutes: Double) -> DraftItem {
        let draft = DraftItem(sourceItemID: source, title: "Draft")
        draft.createdAt = Date(timeIntervalSinceReferenceDate: minutes * 60)
        return draft
    }

    @Test func prefersOldestDraftFromSameImport() {
        let current = draft(importA, minutes: 1)
        let second = draft(importA, minutes: 2)
        let third = draft(importA, minutes: 3)
        let other = draft(importB, minutes: 9)
        #expect(current.nextToReview(in: [other, third, second, current])?.id == second.id)
    }

    @Test func thenContinuesWithNewestOtherImport() {
        let current = draft(importA, minutes: 5)
        let old = draft(importB, minutes: 1)
        let new = draft(UUID(), minutes: 4)
        #expect(current.nextToReview(in: [old, current, new])?.id == new.id)
    }

    @Test func skipsApprovedAndDismissedDrafts() {
        let current = draft(importA, minutes: 1)
        let approved = draft(importA, minutes: 2)
        approved.isApproved = true
        let dismissed = draft(importB, minutes: 3)
        dismissed.isDismissed = true
        #expect(current.nextToReview(in: [current, approved, dismissed]) == nil)
    }

    @Test func onlyOfficialLinksNeedConfirming() {
        let draft = draft(importA, minutes: 1)
        draft.requiresLinkConfirmation = true
        draft.originalSourceURLString = "https://recipes.example.org/soup"
        #expect(!draft.hasLinkToConfirm)
        draft.officialURLString = "https://recipes.example.org"
        #expect(draft.hasLinkToConfirm)
    }

    @Test func ocrOnlyDraftsAreRecognized() async throws {
        let input = ProcessingInput(ocrText: "Garden Club Grant", sourceType: .sharedText)
        let item = try #require(try await OCROnlyProcessingService().analyze(input: input).items.first)
        let source = SourceItem(sourceType: .sharedText)
        #expect(DraftItemMapper.makeDraft(from: item, source: source).isFromOCROnly)
        #expect(!draft(importA, minutes: 1).isFromOCROnly)
    }

    @Test func unavailableSearchReportsAnError() async {
        await #expect(throws: WebSearchError.self) {
            _ = try await DisabledWebSearchService().search(query: "library", organizationHint: nil)
        }
    }
}
