import Foundation

nonisolated struct SharePayload: Codable, Sendable, Equatable {
    var id: UUID
    var createdAt: Date
    var sourceApplication: String?
    var title: String?
    var text: String?
    var urlString: String?
    var imageFilename: String?
    var sourceTypeHint: String

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        sourceApplication: String? = nil,
        title: String? = nil,
        text: String? = nil,
        urlString: String? = nil,
        imageFilename: String? = nil,
        sourceTypeHint: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sourceApplication = sourceApplication
        self.title = title
        self.text = text
        self.urlString = urlString
        self.imageFilename = imageFilename
        self.sourceTypeHint = sourceTypeHint
    }
}
