import Foundation
import SwiftData

nonisolated enum ShareImportError: Error, LocalizedError, Sendable {
    case containerUnavailable
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .containerUnavailable: return "App Group container is unavailable."
        case .decodeFailed: return "Could not decode a share payload."
        }
    }
}

@MainActor
final class ShareImportService {
    private let mediaStore: MediaStore
    private let log = SiftLogger.imports

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }

    /// Ingests pending JSON payloads, creates `SourceItem`s, deletes payloads after success.
    @discardableResult
    func ingestPendingPayloads(modelContext: ModelContext) async throws -> [SourceItem] {
        guard let folder = AppGroupConstants.pendingImportsURL else {
            throw ShareImportError.containerUnavailable
        }

        let files = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension.lowercased() == "json" }

        var created: [SourceItem] = []
        for file in files {
            do {
                let data = try Data(contentsOf: file)
                let payload = try JSONDecoder().decode(SharePayload.self, from: data)
                let source = try await createSourceItem(from: payload, modelContext: modelContext)
                created.append(source)
                try? FileManager.default.removeItem(at: file)
            } catch {
                log.error("Failed to ingest share payload", error: error)
            }
        }

        if !created.isEmpty {
            try modelContext.save()
            log.info("Ingested \(created.count) share payloads")
        }
        return created
    }

    func createSourceItem(from payload: SharePayload, modelContext: ModelContext) async throws -> SourceItem {
        var localMedia: String?
        var thumbnail: String?
        var hash: String?

        if let imageFilename = payload.imageFilename {
            localMedia = try await mediaStore.copyFromAppGroup(filename: imageFilename)
            if let media = localMedia {
                let data = try await mediaStore.loadImage(media)
                hash = await mediaStore.contentHash(of: data)
                if let thumb = try? await mediaStore.makeThumbnail(from: data) {
                    thumbnail = try? await mediaStore.saveImage(
                        thumb,
                        preferredName: "thumb-\(UUID().uuidString).jpg"
                    )
                }
            }
        }

        let hint = SourceType(rawValue: payload.sourceTypeHint) ?? .sharedText
        let source = SourceItem(
            sourceType: hint,
            sourceApplication: payload.sourceApplication,
            originalText: payload.text ?? payload.title,
            originalURLString: payload.urlString,
            localMediaFilename: localMedia,
            thumbnailFilename: thumbnail,
            processingStatus: .queued,
            contentHash: hash
        )
        modelContext.insert(source)
        return source
    }
}
