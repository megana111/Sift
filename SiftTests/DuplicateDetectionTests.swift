import Testing
import Foundation
@testable import Sift

struct DuplicateDetectionTests {
    @Test func exactHashMatch() {
        let service = DuplicateDetectionService()
        let a = DuplicateCandidate(id: UUID(), contentHash: "abc", originalURLString: nil, ocrText: nil)
        let b = DuplicateCandidate(id: UUID(), contentHash: "abc", originalURLString: nil, ocrText: nil)
        #expect(service.isPossibleDuplicate(a, against: [b]))
    }

    @Test func normalizedURLMatch() {
        let service = DuplicateDetectionService()
        let a = DuplicateCandidate(
            id: UUID(),
            contentHash: nil,
            originalURLString: "https://Example.com/event",
            ocrText: nil
        )
        let b = DuplicateCandidate(
            id: UUID(),
            contentHash: nil,
            originalURLString: "https://example.com/event/",
            ocrText: nil
        )
        #expect(service.isPossibleDuplicate(a, against: [b]))
    }
}
