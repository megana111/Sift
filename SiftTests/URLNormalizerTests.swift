import Testing
@testable import Sift

struct URLNormalizerTests {
    @Test func stripsTrackingParams() {
        let normalized = URLNormalizer.normalize("https://Example.com/path/?utm_source=x&id=1")
        #expect(normalized?.contains("utm_source") == false)
        #expect(normalized?.lowercased().contains("example.com/path") == true)
    }

    @Test func addsHTTPSWhenMissing() {
        let normalized = URLNormalizer.normalize("example.com/a")
        #expect(normalized?.hasPrefix("https://") == true)
    }
}
