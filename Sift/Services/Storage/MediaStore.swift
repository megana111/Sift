import Foundation
import UIKit
import CryptoKit

nonisolated enum MediaStoreError: Error, LocalizedError, Sendable {
    case directoryUnavailable
    case writeFailed
    case readFailed
    case invalidImageData
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .directoryUnavailable: return "Media directory is unavailable."
        case .writeFailed: return "Failed to write media file."
        case .readFailed: return "Failed to read media file."
        case .invalidImageData: return "Invalid image data."
        case .notFound(let name): return "Media file not found: \(name)."
        }
    }
}

actor MediaStore {
    static let shared = MediaStore()

    private let fileManager: FileManager
    private let log = SiftLogger.storage
    private let mediaDirectoryName = "Media"

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    private var mediaDirectoryURL: URL {
        get throws {
            let support = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let url = support.appendingPathComponent(mediaDirectoryName, isDirectory: true)
            if !fileManager.fileExists(atPath: url.path) {
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            }
            return url
        }
    }

    func fileURL(for filename: String) throws -> URL {
        try mediaDirectoryURL.appendingPathComponent(filename)
    }

    @discardableResult
    func saveImage(_ data: Data, preferredName: String? = nil) throws -> String {
        guard UIImage(data: data) != nil else {
            throw MediaStoreError.invalidImageData
        }
        let filename = preferredName ?? "\(UUID().uuidString).jpg"
        let url = try fileURL(for: filename)
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            log.error("Failed to save image", error: error)
            throw MediaStoreError.writeFailed
        }
        log.info("Saved media file")
        return filename
    }

    func loadImage(_ filename: String) throws -> Data {
        let url = try fileURL(for: filename)
        guard fileManager.fileExists(atPath: url.path) else {
            throw MediaStoreError.notFound(filename)
        }
        do {
            return try Data(contentsOf: url)
        } catch {
            throw MediaStoreError.readFailed
        }
    }

    func delete(_ filename: String) throws {
        let url = try fileURL(for: filename)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
        log.info("Deleted media file")
    }

    func exists(_ filename: String) -> Bool {
        guard let url = try? fileURL(for: filename) else { return false }
        return fileManager.fileExists(atPath: url.path)
    }

    /// JPEG thumbnail, longest edge ≤ 400px.
    func makeThumbnail(from data: Data, maxDimension: CGFloat = 400, quality: CGFloat = 0.72) throws -> Data {
        try resizeJPEG(data: data, maxDimension: maxDimension, quality: quality)
    }

    /// JPEG for AI upload — keep payloads small to reduce token use / rate limits.
    func resizeForAIUpload(from data: Data, maxDimension: CGFloat = 1024, quality: CGFloat = 0.55) throws -> Data {
        try resizeJPEG(data: data, maxDimension: maxDimension, quality: quality)
    }

    func contentHash(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Removes media files not referenced by `retainedFilenames`.
    func cleanupOrphans(retainedFilenames: Set<String>) throws {
        let directory = try mediaDirectoryURL
        let contents = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        var removed = 0
        for url in contents {
            let name = url.lastPathComponent
            if !retainedFilenames.contains(name) {
                try? fileManager.removeItem(at: url)
                removed += 1
            }
        }
        if removed > 0 {
            log.info("Cleaned \(removed) orphan media files")
        }
    }

    func copyFromAppGroup(filename: String, preferredName: String? = nil) throws -> String {
        guard let sourceURL = AppGroupConstants.sharedMediaURL?.appendingPathComponent(filename) else {
            throw MediaStoreError.directoryUnavailable
        }
        guard fileManager.fileExists(atPath: sourceURL.path) else {
            throw MediaStoreError.notFound(filename)
        }
        let data = try Data(contentsOf: sourceURL)
        let saved = try saveImage(data, preferredName: preferredName ?? filename)
        try? fileManager.removeItem(at: sourceURL)
        return saved
    }

    private nonisolated func resizeJPEG(data: Data, maxDimension: CGFloat, quality: CGFloat) throws -> Data {
        guard let image = UIImage(data: data) else {
            throw MediaStoreError.invalidImageData
        }
        let size = image.size
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = resized.jpegData(compressionQuality: quality) else {
            throw MediaStoreError.writeFailed
        }
        return jpeg
    }
}
