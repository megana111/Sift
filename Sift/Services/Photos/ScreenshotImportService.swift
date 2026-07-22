import Foundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

nonisolated struct ImportedMediaMetadata: Sendable {
    var filename: String
    var thumbnailFilename: String?
    var contentHash: String
    var photoLocalIdentifier: String?
    var photoCreationDate: Date?
    var byteCount: Int
}

nonisolated enum ScreenshotImportError: Error, LocalizedError, Sendable {
    case permissionDenied
    case loadFailed
    case emptySelection

    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "Photos access is required to import screenshots."
        case .loadFailed: return "Could not load the selected photo."
        case .emptySelection: return "No photos were selected."
        }
    }
}

/// PhotosPicker helpers and PHAsset screenshot fetching (`.photoLibrary.screenshot` subtype).
nonisolated final class ScreenshotImportService: @unchecked Sendable {
    private let mediaStore: MediaStore
    private let log = SiftLogger.photos

    init(mediaStore: MediaStore = .shared) {
        self.mediaStore = mediaStore
    }

    func permissionStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestPermission() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func loadImageData(from item: PhotosPickerItem) async throws -> Data {
        if let data = try await item.loadTransferable(type: Data.self) {
            return data
        }
        throw ScreenshotImportError.loadFailed
    }

    func importPhotosPickerItems(_ items: [PhotosPickerItem]) async throws -> [ImportedMediaMetadata] {
        guard !items.isEmpty else { throw ScreenshotImportError.emptySelection }
        var results: [ImportedMediaMetadata] = []
        for item in items {
            let data = try await loadImageData(from: item)
            let meta = try await importImageData(data, photoLocalIdentifier: nil, photoCreationDate: nil)
            results.append(meta)
        }
        return results
    }

    func fetchScreenshots(after date: Date?) async throws -> [PHAsset] {
        let status = permissionStatus()
        guard status == .authorized || status == .limited else {
            throw ScreenshotImportError.permissionDenied
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: self.fetchScreenshotsSync(after: date))
            }
        }
    }

    func importScreenshots(after date: Date?) async throws -> [ImportedMediaMetadata] {
        let assets = try await fetchScreenshots(after: date)
        var results: [ImportedMediaMetadata] = []
        for asset in assets {
            guard let data = try await imageData(for: asset) else { continue }
            let meta = try await importImageData(
                data,
                photoLocalIdentifier: asset.localIdentifier,
                photoCreationDate: asset.creationDate
            )
            results.append(meta)
        }
        log.info("Imported \(results.count) screenshots into MediaStore")
        return results
    }

    func importImageData(
        _ data: Data,
        photoLocalIdentifier: String?,
        photoCreationDate: Date?
    ) async throws -> ImportedMediaMetadata {
        let hash = await mediaStore.contentHash(of: data)
        let filename = try await mediaStore.saveImage(data)
        let thumb = try await mediaStore.makeThumbnail(from: data)
        let thumbName = try await mediaStore.saveImage(thumb, preferredName: "thumb-\(UUID().uuidString).jpg")
        return ImportedMediaMetadata(
            filename: filename,
            thumbnailFilename: thumbName,
            contentHash: hash,
            photoLocalIdentifier: photoLocalIdentifier,
            photoCreationDate: photoCreationDate,
            byteCount: data.count
        )
    }

    func imageData(for asset: PHAsset) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .none
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: data)
            }
        }
    }

    private func fetchScreenshotsSync(after date: Date?) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false

        var predicates: [NSPredicate] = [
            NSPredicate(format: "(mediaSubtype & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        ]
        if let date {
            predicates.append(NSPredicate(format: "creationDate > %@", date as NSDate))
        }
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)

        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }
}
