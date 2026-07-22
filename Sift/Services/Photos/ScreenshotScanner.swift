import Foundation
import Photos
import UIKit

struct ScreenshotAsset: Identifiable, Hashable {
    var id: String { localIdentifier }
    let localIdentifier: String
    let creationDate: Date?
}

final class ScreenshotScanner: @unchecked Sendable {
    private let log = SiftLogger.photos

    func authorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func countNewScreenshots(since date: Date?) async throws -> Int {
        try await fetchNewScreenshots(since: date).count
    }

    func fetchNewScreenshots(since date: Date?) async throws -> [ScreenshotAsset] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw ScreenshotScannerError.permissionDenied
        }

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let assets = try self.fetchScreenshotsSync(since: date)
                    continuation.resume(returning: assets)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func imageData(for asset: ScreenshotAsset) async throws -> Data? {
        guard let phAsset = PHAsset.fetchAssets(
            withLocalIdentifiers: [asset.localIdentifier],
            options: nil
        ).firstObject else {
            return nil
        }

        return try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .none
            options.isSynchronous = false

            PHImageManager.default().requestImageDataAndOrientation(
                for: phAsset,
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

    private func fetchScreenshotsSync(since date: Date?) throws -> [ScreenshotAsset] {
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
        var assets: [ScreenshotAsset] = []
        result.enumerateObjects { asset, _, _ in
            assets.append(
                ScreenshotAsset(
                    localIdentifier: asset.localIdentifier,
                    creationDate: asset.creationDate
                )
            )
        }
        log.info("Found \(assets.count) new screenshots")
        return assets
    }
}

enum ScreenshotScannerError: LocalizedError {
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Photos access is required to scan for new screenshots."
        }
    }
}
