import Foundation
import SwiftData
import SwiftUI
import UIKit
import UserNotifications
import Photos
import PhotosUI
import Observation

@Observable
@MainActor
final class AppEnvironment {
    let settings: SettingsStore
    let keychain: KeychainStore
    let mediaStore: MediaStore
    let router: AppRouter
    let notificationService: NotificationService
    let screenshotScanner: ScreenshotScanner
    let screenshotImportService: ScreenshotImportService
    let shareImportService: ShareImportService
    let duplicateDetectionService: DuplicateDetectionService
    let webSearchService: any WebSearchService
    let ocrService: any OCRService

    private(set) var modelContainer: ModelContainer
    private(set) var processingCoordinator: ProcessingCoordinator?

    var isQueuePaused = false
    var lastErrorMessage: String?
    var newScreenshotCount = 0
    private(set) var providersWithKey: Set<AIProvider> = []
    var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    var isImportingScreenshots = false
    var screenshotImportProgress: Double = 0
    var screenshotImportCompleted = 0
    var screenshotImportTotal = 0
    var statusBannerMessage: String?

    private let log = SiftLogger.app
    private var thumbnailCache: [String: UIImage] = [:]

    /// Optional hook set once ProcessingCoordinator is available.
    var enqueueHandler: ((UUID) async -> Void)?
    var pauseHandler: (() async -> Void)?
    var resumeHandler: (() async -> Void)?
    var retryHandler: ((UUID) async -> Void)?
    var processNextHandler: (() async -> Void)?

    init(
        settings: SettingsStore = .shared,
        keychain: KeychainStore = .shared,
        mediaStore: MediaStore = .shared,
        webSearchService: (any WebSearchService)? = nil,
        ocrService: any OCRService = VisionOCRService(),
        modelContainer: ModelContainer? = nil
    ) {
        self.settings = settings
        self.keychain = keychain
        self.mediaStore = mediaStore
        self.router = AppRouter()
        self.notificationService = NotificationService()
        self.screenshotScanner = ScreenshotScanner()
        self.screenshotImportService = ScreenshotImportService(mediaStore: mediaStore)
        self.shareImportService = ShareImportService(mediaStore: mediaStore)
        self.duplicateDetectionService = DuplicateDetectionService()
        self.ocrService = ocrService
        self.webSearchService = webSearchService ?? DisabledWebSearchService()
        self.modelContainer = modelContainer ?? (try! Self.makeModelContainer())
        wireProcessingCoordinator()
    }

    static func makeModelContainer() throws -> ModelContainer {
        let schema = Schema([
            SourceItem.self,
            DraftItem.self,
            SiftTask.self,
            SiftCollection.self,
            CollectionMembership.self,
            ReminderRecord.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        wireProcessingCoordinator()
    }

    func wireProcessingCoordinator() {
        // Idempotent: keep an existing live coordinator unless handlers were cleared.
        if processingCoordinator != nil, enqueueHandler != nil, processNextHandler != nil {
            return
        }

        let settings = self.settings
        let keychain = self.keychain
        let mediaStore = self.mediaStore
        let ocrService = self.ocrService
        let duplicateService = self.duplicateDetectionService
        let container = self.modelContainer

        let coordinator = ProcessingCoordinator(
            mediaStore: mediaStore,
            ocrService: ocrService,
            duplicateService: duplicateService,
            aiFactory: {
                await Self.makeAIService(settings: settings, keychain: keychain)
            },
            pipelineFactory: {
                SwiftDataProcessingPipeline(modelContext: container.mainContext)
            },
            uploadImages: { settings.uploadImagesToAI }
        )
        processingCoordinator = coordinator

        enqueueHandler = { id in await coordinator.enqueue(id) }
        pauseHandler = { await coordinator.pause() }
        resumeHandler = { await coordinator.resume() }
        retryHandler = { id in await coordinator.retry(id) }
        processNextHandler = { await coordinator.processNextIfNeeded() }
    }

    static func makeAIService(
        settings: SettingsStore,
        keychain: any KeychainStoreProtocol
    ) async -> any AIProcessingService {
        let provider = settings.aiProvider
        let hasKey = await keychain.hasValue(for: provider.keychainKey)
        guard !settings.ocrOnlyMode, hasKey else { return OCROnlyProcessingService() }

        switch provider {
        case .claude:
            return ClaudeProcessingService(
                apiKeyProvider: { try await keychain.load(.anthropicAPIKey) },
                model: settings.claudeModel,
                uploadImages: settings.uploadImagesToAI
            )
        case .openAI:
            return OpenAIProcessingService(
                apiKeyProvider: { try await keychain.load(.openaiAPIKey) },
                model: settings.preferredAIModel.isEmpty ? "gpt-4o-mini" : settings.preferredAIModel,
                uploadImages: settings.uploadImagesToAI
            )
        }
    }

    func refreshKeyStatus() async {
        var found: Set<AIProvider> = []
        for provider in AIProvider.allCases where await keychain.hasValue(for: provider.keychainKey) {
            found.insert(provider)
        }
        providersWithKey = found
        // OpenAI was the only choice before Claude was added, so anyone already using it stays on it.
        if !settings.hasChosenAIProvider, found == [.openAI] {
            settings.aiProvider = .openAI
        }
        notificationAuthorizationStatus = await notificationService.authorizationStatus()
    }

    // MARK: - Launch

    func performLaunchTasks(modelContext: ModelContext) async {
        await refreshKeyStatus()
        await ingestPendingSharePayloads(modelContext: modelContext)
        await recoverStuckProcessing(modelContext: modelContext)
        await resumeQueuedSources(modelContext: modelContext)

        if hasPhotosAccess {
            if settings.autoCheckScreenshotsOnLaunch {
                await refreshNewScreenshotCount()
            }
            // Selecting screenshots in the Photos permission sheet only grants access —
            // import them into Sift and enqueue processing.
            if settings.autoImportScreenshotsOnAccess, !settings.hasImportedAccessibleScreenshots {
                do {
                    let imported = try await importAccessibleScreenshots(modelContext: modelContext)
                    if imported > 0 {
                        statusBannerMessage = "Imported \(imported) screenshots. Review drafts in Inbox as they finish processing."
                    }
                } catch {
                    log.error("Auto-import screenshots failed", error: error)
                    lastErrorMessage = error.localizedDescription
                }
            }
        }

        if !isQueuePaused {
            await processNextIfNeeded()
        }
    }

    /// Re-queue every SourceItem still marked queued (in-memory queue does not survive relaunch).
    func resumeQueuedSources(modelContext: ModelContext) async {
        let queuedRaw = ProcessingStatus.queued.rawValue
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.processingStatusRawValue == queuedRaw }
        )
        do {
            let queued = try modelContext.fetch(descriptor)
            for item in queued {
                await enqueue(sourceItemID: item.id)
            }
            if !queued.isEmpty {
                log.info("Resumed \(queued.count) queued source items")
            }
        } catch {
            log.error("Failed resuming queued sources", error: error)
        }
    }

    /// Imports every accessible screenshot (full or limited library) and enqueues processing.
    @discardableResult
    func importAccessibleScreenshots(modelContext: ModelContext) async throws -> Int {
        guard !isImportingScreenshots else { return 0 }
        guard hasPhotosAccess else {
            throw ScreenshotImportError.permissionDenied
        }

        isImportingScreenshots = true
        screenshotImportProgress = 0
        screenshotImportCompleted = 0
        defer { isImportingScreenshots = false }

        // Ignore last scan date for the initial accessible import.
        let assets = try await screenshotScanner.fetchNewScreenshots(since: nil)
        screenshotImportTotal = assets.count
        guard !assets.isEmpty else {
            settings.hasImportedAccessibleScreenshots = true
            settings.lastScreenshotScanDate = .now
            newScreenshotCount = 0
            return 0
        }

        var imported = 0
        for (index, asset) in assets.enumerated() {
            do {
                guard let data = try await screenshotScanner.imageData(for: asset) else { continue }
                _ = try await importImageData(
                    data,
                    sourceType: .screenshot,
                    photoLocalIdentifier: asset.localIdentifier,
                    photoCreationDate: asset.creationDate,
                    modelContext: modelContext
                )
                imported += 1
            } catch {
                log.error("Failed importing screenshot asset", error: error)
            }
            screenshotImportCompleted = index + 1
            screenshotImportProgress = Double(index + 1) / Double(assets.count)
        }

        settings.hasImportedAccessibleScreenshots = true
        settings.lastScreenshotScanDate = .now
        await refreshNewScreenshotCount()
        await processNextIfNeeded()
        log.info("Imported \(imported) accessible screenshots")
        return imported
    }

    func ingestPendingSharePayloads(modelContext: ModelContext) async {
        do {
            let created = try await shareImportService.ingestPendingPayloads(modelContext: modelContext)
            for source in created {
                await enqueue(sourceItemID: source.id)
            }
        } catch {
            log.error("Failed ingesting share payloads", error: error)
            lastErrorMessage = "Could not import shared content."
        }
    }

    func recoverStuckProcessing(modelContext: ModelContext) async {
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.processingStatusRawValue == "processing" }
        )
        do {
            let stuck = try modelContext.fetch(descriptor)
            for item in stuck {
                item.processingStatus = .queued
                item.processingErrorMessage = nil
                item.updatedAt = .now
                await enqueue(sourceItemID: item.id)
            }
            if !stuck.isEmpty {
                try modelContext.save()
                log.info("Recovered \(stuck.count) stuck processing items")
            }
        } catch {
            log.error("Failed recovering stuck items", error: error)
        }
    }

    // MARK: - Queue

    func pauseQueue() {
        isQueuePaused = true
        Task { await pauseHandler?() }
    }

    func resumeQueue() {
        isQueuePaused = false
        Task {
            await resumeHandler?()
            await processNextIfNeeded()
        }
    }

    func deleteTask(_ task: SiftTask, modelContext: ModelContext) {
        let service = TaskDeletionService(notificationService: notificationService, mediaStore: mediaStore)
        Task {
            do {
                try await service.delete(task, modelContext: modelContext)
            } catch {
                log.error("Failed deleting task", error: error)
                lastErrorMessage = "Could not delete the task."
            }
        }
    }

    func enqueue(sourceItemID: UUID) async {
        if let enqueueHandler {
            await enqueueHandler(sourceItemID)
        }
        await processNextIfNeeded()
    }

    func retry(sourceItemID: UUID) async {
        if let retryHandler {
            await retryHandler(sourceItemID)
        } else {
            let context = modelContainer.mainContext
            let descriptor = FetchDescriptor<SourceItem>(
                predicate: #Predicate { $0.id == sourceItemID }
            )
            if let item = try? context.fetch(descriptor).first {
                item.processingStatus = .queued
                item.processingErrorMessage = nil
                item.updatedAt = .now
                try? context.save()
                await enqueue(sourceItemID: sourceItemID)
            }
        }
    }

    func retryAllFailed(modelContext: ModelContext) async {
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.processingStatusRawValue == "failed" }
        )
        guard let failed = try? modelContext.fetch(descriptor) else { return }
        for item in failed {
            item.processingStatus = .queued
            item.processingErrorMessage = nil
            item.updatedAt = .now
            await enqueue(sourceItemID: item.id)
        }
        try? modelContext.save()
    }

    func processNextIfNeeded() async {
        guard !isQueuePaused else { return }
        await processNextHandler?()
    }

    // MARK: - Import

    func importImageData(
        _ data: Data,
        sourceType: SourceType = .screenshot,
        photoLocalIdentifier: String? = nil,
        photoCreationDate: Date? = nil,
        modelContext: ModelContext
    ) async throws -> SourceItem {
        let hash = await mediaStore.contentHash(of: data)
        let existing = try findDuplicate(hash: hash, modelContext: modelContext)
        if let existing {
            existing.isPossibleDuplicate = true
            existing.updatedAt = .now
            try modelContext.save()
            return existing
        }

        let filename = try await mediaStore.saveImage(data)
        let thumbData = try await mediaStore.makeThumbnail(from: data)
        let thumbName = try await mediaStore.saveImage(thumbData, preferredName: "thumb-\(UUID().uuidString).jpg")

        let source = SourceItem(
            sourceType: sourceType,
            localMediaFilename: filename,
            thumbnailFilename: thumbName,
            photoLocalIdentifier: photoLocalIdentifier,
            photoCreationDate: photoCreationDate,
            processingStatus: .queued,
            contentHash: hash
        )
        modelContext.insert(source)
        try modelContext.save()
        await enqueue(sourceItemID: source.id)
        return source
    }

    func importPhotosPickerItems(_ items: [PhotosPickerItem], modelContext: ModelContext) async throws -> Int {
        var imported = 0
        for item in items {
            guard let data = try await item.loadTransferable(type: Data.self) else { continue }
            _ = try await importImageData(data, sourceType: .screenshot, modelContext: modelContext)
            imported += 1
        }
        return imported
    }

    func importPastedText(_ text: String, urlString: String?, modelContext: ModelContext) async throws -> SourceItem {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedURL = urlString ?? Self.firstURL(in: trimmed)?.absoluteString
        let sourceType: SourceType = (resolvedURL != nil && trimmed == (resolvedURL ?? "")) ? .url : .sharedText
        let source = SourceItem(
            sourceType: sourceType,
            originalText: trimmed.isEmpty ? nil : trimmed,
            originalURLString: resolvedURL,
            processingStatus: .queued
        )
        modelContext.insert(source)
        try modelContext.save()
        await enqueue(sourceItemID: source.id)
        return source
    }

    func refreshNewScreenshotCount() async {
        do {
            newScreenshotCount = try await screenshotScanner.countNewScreenshots(since: settings.lastScreenshotScanDate)
        } catch {
            log.error("Screenshot scan count failed", error: error)
            newScreenshotCount = 0
        }
    }

    func fetchNewScreenshots() async throws -> [ScreenshotAsset] {
        try await screenshotScanner.fetchNewScreenshots(since: settings.lastScreenshotScanDate)
    }

    func importScreenshotAssets(_ assets: [ScreenshotAsset], modelContext: ModelContext) async throws -> Int {
        var imported = 0
        for asset in assets {
            guard let data = try await screenshotScanner.imageData(for: asset) else { continue }
            _ = try await importImageData(
                data,
                sourceType: .screenshot,
                photoLocalIdentifier: asset.localIdentifier,
                photoCreationDate: asset.creationDate,
                modelContext: modelContext
            )
            imported += 1
        }
        settings.lastScreenshotScanDate = .now
        await refreshNewScreenshotCount()
        return imported
    }

    // MARK: - Media

    func thumbnailImage(for source: SourceItem?) -> UIImage? {
        guard let source else { return nil }
        let name = source.thumbnailFilename ?? source.localMediaFilename
        guard let name else { return nil }
        if let cached = thumbnailCache[name] { return cached }
        // Synchronously attempt cache warm from actor via continuation is awkward;
        // load via Task and return nil first frame — use sync helper path.
        return loadThumbnailSync(filename: name)
    }

    func fullImage(for source: SourceItem?) async -> UIImage? {
        guard let name = source?.localMediaFilename ?? source?.thumbnailFilename else { return nil }
        do {
            let data = try await mediaStore.loadImage(name)
            return UIImage(data: data)
        } catch {
            return nil
        }
    }

    private func loadThumbnailSync(filename: String) -> UIImage? {
        if let cached = thumbnailCache[filename] { return cached }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let url = support?.appendingPathComponent("Media", isDirectory: true).appendingPathComponent(filename)
        guard let url, let data = try? Data(contentsOf: url), let image = UIImage(data: data) else {
            return nil
        }
        thumbnailCache[filename] = image
        return image
    }

    // MARK: - API key

    private func saveAPIKey(_ key: String, for provider: AIProvider) async throws {
        try await keychain.save(key, for: provider.keychainKey)
        providersWithKey.insert(provider)
        settings.aiProvider = provider
        settings.ocrOnlyMode = false
        // Start (or resume) processing now that cloud AI is available.
        await processNextIfNeeded()
    }

    func deleteAPIKey(for provider: AIProvider) async throws {
        try await keychain.delete(provider.keychainKey)
        providersWithKey.remove(provider)
    }

    /// Checks the key with its provider, then saves it and switches to that provider.
    func validateAndSaveAPIKey(_ key: String, for provider: AIProvider) async throws {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw AppEnvironmentError.missingAPIKey }
        let request = provider.keyCheckRequest(key: value)

        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppEnvironmentError.network
        }
        switch http.statusCode {
        case 200:
            try await saveAPIKey(value, for: provider)
        case 401, 403:
            throw AppEnvironmentError.invalidAPIKey
        case 429:
            throw AppEnvironmentError.rateLimited
        default:
            throw AppEnvironmentError.serverError(http.statusCode)
        }
    }

    func saveSearchAPIKey(_ key: String) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppEnvironmentError.invalidAPIKey }
        try await keychain.save(trimmed, for: .searchAPIKey)
        settings.searchAPIKeyConfigured = true
    }

    func deleteSearchAPIKey() async throws {
        try await keychain.delete(.searchAPIKey)
        settings.searchAPIKeyConfigured = false
    }

    // MARK: - Privacy

    func exportAllDataJSON(modelContext: ModelContext) throws -> Data {
        let sources = try modelContext.fetch(FetchDescriptor<SourceItem>())
        let drafts = try modelContext.fetch(FetchDescriptor<DraftItem>())
        let tasks = try modelContext.fetch(FetchDescriptor<SiftTask>())
        let collections = try modelContext.fetch(FetchDescriptor<SiftCollection>())

        let payload: [String: Any] = [
            "exportedAt": ISO8601DateFormatter().string(from: .now),
            "sources": sources.map { sourceExport($0) },
            "drafts": drafts.map { draftExport($0) },
            "tasks": tasks.map { taskExport($0) },
            "collections": collections.map { ["id": $0.id.uuidString, "name": $0.name, "iconName": $0.iconName as Any] }
        ]
        return try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    }

    func deleteAllData(modelContext: ModelContext) async throws {
        try modelContext.delete(model: ReminderRecord.self)
        try modelContext.delete(model: CollectionMembership.self)
        try modelContext.delete(model: DraftItem.self)
        try modelContext.delete(model: SiftTask.self)
        try modelContext.delete(model: SiftCollection.self)

        let sources = try modelContext.fetch(FetchDescriptor<SourceItem>())
        var filenames = Set<String>()
        for source in sources {
            if let name = source.localMediaFilename { filenames.insert(name) }
            if let name = source.thumbnailFilename { filenames.insert(name) }
            modelContext.delete(source)
        }
        try modelContext.save()
        for name in filenames {
            try? await mediaStore.delete(name)
        }
        thumbnailCache.removeAll()
        await notificationService.removeAllPending()
        log.info("Deleted all local app data")
    }

    // MARK: - Photos permission

    func requestPhotosAccess() async -> PHAuthorizationStatus {
        await screenshotImportService.requestPermission()
    }

    func photosAuthorizationStatus() -> PHAuthorizationStatus {
        screenshotImportService.permissionStatus()
    }

    var hasPhotosAccess: Bool {
        let status = photosAuthorizationStatus()
        return status == .authorized || status == .limited
    }

    /// Call after Photos permission is granted to import accessible screenshots if needed.
    func handlePhotosAccessGranted(modelContext: ModelContext) async {
        guard hasPhotosAccess else { return }
        await refreshNewScreenshotCount()
        guard settings.autoImportScreenshotsOnAccess, !settings.hasImportedAccessibleScreenshots else { return }
        do {
            let imported = try await importAccessibleScreenshots(modelContext: modelContext)
            if imported > 0 {
                statusBannerMessage = "Imported \(imported) screenshots. Open Inbox to review AI drafts."
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Private

    private func findDuplicate(hash: String, modelContext: ModelContext) throws -> SourceItem? {
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.contentHash == hash }
        )
        return try modelContext.fetch(descriptor).first
    }

    private static func firstURL(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = detector?.firstMatch(in: text, options: [], range: range),
              let urlRange = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[urlRange]))
    }

    private func sourceExport(_ source: SourceItem) -> [String: Any] {
        [
            "id": source.id.uuidString,
            "sourceType": source.sourceTypeRawValue,
            "originalText": source.originalText as Any,
            "originalURL": source.originalURLString as Any,
            "status": source.processingStatusRawValue,
            "importedAt": ISO8601DateFormatter().string(from: source.importedAt)
        ]
    }

    private func draftExport(_ draft: DraftItem) -> [String: Any] {
        [
            "id": draft.id.uuidString,
            "title": draft.title,
            "category": draft.categoryRawValue,
            "isApproved": draft.isApproved,
            "isDismissed": draft.isDismissed
        ]
    }

    private func taskExport(_ task: SiftTask) -> [String: Any] {
        [
            "id": task.id.uuidString,
            "title": task.title,
            "category": task.categoryRawValue,
            "status": task.statusRawValue,
            "dueDate": task.dueDate.map { ISO8601DateFormatter().string(from: $0) } as Any
        ]
    }
}

enum AppEnvironmentError: LocalizedError {
    case missingAPIKey
    case invalidAPIKey
    case rateLimited
    case network
    case serverError(Int)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "No API key is configured."
        case .invalidAPIKey: return "The API key is invalid."
        case .rateLimited: return "The AI provider rate-limited the request. Try again shortly."
        case .network: return "Network unavailable."
        case .serverError(let code): return "Server error (\(code))."
        }
    }
}
