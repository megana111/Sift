import Testing
import Foundation
@testable import Sift

struct SharePayloadTests {
    @Test func roundTripEncodeDecode() throws {
        let payload = SharePayload(
            sourceApplication: "com.apple.mobilenotes",
            title: "Note",
            text: "Hello from Notes",
            urlString: nil,
            imageFilename: nil,
            sourceTypeHint: "note"
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SharePayload.self, from: data)
        #expect(decoded.text == "Hello from Notes")
        #expect(decoded.sourceTypeHint == "note")
    }
}
