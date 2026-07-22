import Foundation

struct SharePayload: Codable {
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

enum ShareAppGroup {
    static let identifier = "group.com.siftapp.ios"
    static let pendingFolderName = "PendingImports"
    static let mediaFolderName = "SharedMedia"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    static var pendingImportsURL: URL? {
        guard let container = containerURL else { return nil }
        let url = container.appendingPathComponent(pendingFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var sharedMediaURL: URL? {
        guard let container = containerURL else { return nil }
        let url = container.appendingPathComponent(mediaFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func writePayload(_ payload: SharePayload) throws {
        guard let folder = pendingImportsURL else {
            throw ShareError.containerUnavailable
        }
        let fileURL = folder.appendingPathComponent("\(payload.id.uuidString).json")
        let data = try JSONEncoder().encode(payload)
        try data.write(to: fileURL, options: [.atomic])
    }

    enum ShareError: Error {
        case containerUnavailable
    }
}
