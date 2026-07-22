import Testing
import Foundation
@testable import Sift

struct AIExtractionTests {
    @Test func decodesFellowshipScenario() throws {
        let json = """
        {
          "source_summary": "Fellowship application",
          "contains_actionable_information": true,
          "items": [{
            "title": "Apply to Future Builders Fellowship",
            "summary_text": "A fellowship for first-year college students.",
            "category": "application",
            "due_date": "2026-09-14T23:59:00-04:00",
            "due_date_text": "Applications close September 14",
            "due_date_is_inferred": false,
            "eligibility_text": "Open to first-year college students",
            "suggested_search_query": "Future Builders Fellowship official application",
            "suggested_collection_names": ["Applications"],
            "evidence_text": "Applications close September 14.",
            "confidence": 0.94,
            "date_confidence": 0.95
          }]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(AIExtractionResponse.self, from: json)
        let validated = AIResponseValidator.validate(decoded)
        #expect(validated.items.count == 1)
        #expect(validated.items[0].title.contains("Future Builders"))
        #expect(validated.items[0].resolvedCategory == .application)
    }

    @Test func rejectsInvalidCategoryAndClampsConfidence() throws {
        let json = """
        {
          "source_summary": "x",
          "contains_actionable_information": true,
          "items": [{
            "title": "Something",
            "category": "not-a-real-category",
            "confidence": 4.2
          }]
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AIExtractionResponse.self, from: json)
        let validated = AIResponseValidator.validate(decoded)
        #expect(validated.items.count == 1)
        #expect(validated.items[0].category == ItemCategory.task.rawValue)
        #expect(validated.items[0].confidence == 1.0)
    }

    @Test func zeroItemResponse() throws {
        let json = """
        {
          "source_summary": "Meme",
          "contains_actionable_information": false,
          "items": []
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AIExtractionResponse.self, from: json)
        #expect(decoded.items.isEmpty)
    }

    @Test func mockReturnsMultipleRestaurants() async throws {
        let service = MockAIProcessingService()
        let input = ProcessingInput(
            ocrText: "5 affordable restaurants to try in Boston:\n1. Cafe Luna\n2. Veggie Galaxy",
            sourceType: .screenshot
        )
        let response = try await service.analyze(input: input)
        #expect(response.items.count == 5)
        #expect(response.items.allSatisfy { $0.resolvedCategory == .place })
    }

    @Test func malformedJSONThrowsFromOpenAIPathViaValidatorDrop() throws {
        let bad = AIExtractionResponse(
            sourceSummary: "bad",
            containsActionableInformation: true,
            items: [AIExtractedItem(title: "   ", category: "task", confidence: 0.5)]
        )
        let validated = AIResponseValidator.validate(bad)
        #expect(validated.items.isEmpty)
        #expect(validated.containsActionableInformation == false)
    }

    @Test func decodesMessyModelOutputWithDefaults() throws {
        let content = """
        ```json
        {
          "source_summary": "Event flyer",
          "contains_actionable_information": "true",
          "items": [
            {
              "title": "RSVP to community picnic",
              "category": "event",
              "confidence": "high",
              "due_date_is_inferred": "yes",
              "due_date_confidence": "0.7",
              "suggested_collection_names": "Events, Local"
            },
            {
              "title": "",
              "category": "task"
            },
            {
              "title": "Bring sunscreen",
              "confidence": 1
            }
          ]
        }
        ```
        """
        let decoded = try AIJSONParsing.decodeExtraction(from: content)
        let validated = AIResponseValidator.validate(decoded)
        #expect(validated.items.count == 2)
        #expect(validated.items[0].confidence == 0.9)
        #expect(validated.items[0].dateConfidence == 0.7)
        #expect(validated.items[0].suggestedCollectionNames == ["Events", "Local"])
        #expect(validated.items[1].category == ItemCategory.task.rawValue)
        #expect(validated.items[1].confidence == 1.0)
    }

    @Test func skipsBrokenItemsWithoutFailingWholeResponse() throws {
        let json = """
        {
          "source_summary": "Mixed",
          "contains_actionable_information": true,
          "items": [
            {"title": "Valid item", "category": "task", "confidence": 0.8},
            42,
            {"title": "Also valid", "category": "place"}
          ]
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AIExtractionResponse.self, from: json)
        #expect(decoded.items.count == 2)
        #expect(decoded.items[1].confidence == 0.5)
    }
}
