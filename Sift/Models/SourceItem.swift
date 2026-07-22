import Foundation
import SwiftData

@Model
final class SourceItem {
    var id: UUID
    var sourceTypeRawValue: String
    var sourceApplication: String?
    var originalText: String?
    var originalURLString: String?
    var localMediaFilename: String?
    var thumbnailFilename: String?
    var photoLocalIdentifier: String?
    var photoCreationDate: Date?
    var importedAt: Date
    var updatedAt: Date
    var processingStatusRawValue: String
    var processingErrorMessage: String?
    var extractedOCRText: String?
    var contentHash: String?
    var isPossibleDuplicate: Bool
    var isOriginalMediaRetained: Bool
    var lastProcessedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \DraftItem.sourceItem)
    var drafts: [DraftItem] = []

    var sourceType: SourceType {
        get { SourceType(rawValue: sourceTypeRawValue) ?? .screenshot }
        set { sourceTypeRawValue = newValue.rawValue }
    }

    var processingStatus: ProcessingStatus {
        get { ProcessingStatus(rawValue: processingStatusRawValue) ?? .queued }
        set { processingStatusRawValue = newValue.rawValue }
    }

    var originalURL: URL? {
        get {
            guard let originalURLString, !originalURLString.isEmpty else { return nil }
            return URL(string: originalURLString)
        }
        set { originalURLString = newValue?.absoluteString }
    }

    init(
        id: UUID = UUID(),
        sourceType: SourceType = .screenshot,
        sourceApplication: String? = nil,
        originalText: String? = nil,
        originalURLString: String? = nil,
        localMediaFilename: String? = nil,
        thumbnailFilename: String? = nil,
        photoLocalIdentifier: String? = nil,
        photoCreationDate: Date? = nil,
        importedAt: Date = .now,
        updatedAt: Date = .now,
        processingStatus: ProcessingStatus = .queued,
        processingErrorMessage: String? = nil,
        extractedOCRText: String? = nil,
        contentHash: String? = nil,
        isPossibleDuplicate: Bool = false,
        isOriginalMediaRetained: Bool = true,
        lastProcessedAt: Date? = nil
    ) {
        self.id = id
        self.sourceTypeRawValue = sourceType.rawValue
        self.sourceApplication = sourceApplication
        self.originalText = originalText
        self.originalURLString = originalURLString
        self.localMediaFilename = localMediaFilename
        self.thumbnailFilename = thumbnailFilename
        self.photoLocalIdentifier = photoLocalIdentifier
        self.photoCreationDate = photoCreationDate
        self.importedAt = importedAt
        self.updatedAt = updatedAt
        self.processingStatusRawValue = processingStatus.rawValue
        self.processingErrorMessage = processingErrorMessage
        self.extractedOCRText = extractedOCRText
        self.contentHash = contentHash
        self.isPossibleDuplicate = isPossibleDuplicate
        self.isOriginalMediaRetained = isOriginalMediaRetained
        self.lastProcessedAt = lastProcessedAt
    }
}
