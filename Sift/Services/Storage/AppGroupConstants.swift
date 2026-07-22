import Foundation

/// Shared App Group constants used by the main app and share extension.
nonisolated enum AppGroupConstants {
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

    static func pendingPayloadURL(id: UUID) -> URL? {
        pendingImportsURL?.appendingPathComponent("\(id.uuidString).json")
    }
}
