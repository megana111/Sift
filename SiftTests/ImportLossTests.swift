import Testing
import Foundation
import UIKit
@testable import Sift

/// Imports with usable content must always reach review instead of disappearing.
struct ImportLossTests {
    @Test func sharedLinkWithoutTextProducesDraft() async throws {
        let input = ProcessingInput(
            ocrText: "",
            sourceType: .url,
            originalURLString: "https://www.recipes.example.org/soup?ref=share"
        )
        let response = try await OCROnlyProcessingService().analyze(input: input)
        let item = try #require(response.items.first)
        #expect(item.title == "recipes.example.org/soup")
        #expect(item.originalSourceURL?.contains("recipes.example.org/soup") == true)
        #expect(item.requiresLinkConfirmation == true)
    }

    @Test func textStillWinsOverLinkForTitle() async throws {
        let input = ProcessingInput(
            ocrText: "Soup night",
            sourceType: .sharedText,
            originalURLString: "https://recipes.example.org/soup"
        )
        let response = try await OCROnlyProcessingService().analyze(input: input)
        #expect(response.items.first?.title == "Soup night")
    }

    @Test func noTextAndNoLinkProducesNothing() async throws {
        let input = ProcessingInput(ocrText: " \n ", sourceType: .screenshot)
        let response = try await OCROnlyProcessingService().analyze(input: input)
        #expect(response.items.isEmpty)
    }

    @Test(arguments: ["Sign in/apply today", "example.org/en/about", "Annulled fee refund"])
    func titlesContainingPlaceholderTextAreKept(title: String) {
        let item = AIExtractedItem(title: title, category: "task", confidence: 0.5)
        #expect(AIResponseValidator.validateItem(item)?.title == title)
    }

    @Test(arguments: ["N/A", "null", " undefined "])
    func placeholderTitlesAreStillDropped(title: String) {
        let item = AIExtractedItem(title: title, category: "task", confidence: 0.5)
        #expect(AIResponseValidator.validateItem(item) == nil)
    }

    /// Barcode detection is unavailable in the Simulator; text must survive that failure.
    @Test func recognizesTextInImage() async throws {
        let size = CGSize(width: 1000, height: 400)
        let data = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ("Garden Club Grant" as NSString).draw(
                at: CGPoint(x: 60, y: 140),
                withAttributes: [.font: UIFont.systemFont(ofSize: 80), .foregroundColor: UIColor.black]
            )
        }
        let result = try await VisionOCRService().recognize(from: data)
        #expect(result.fullText.contains("Garden Club Grant"))
    }
}
