import Foundation
import SwiftData

/// MainActor pipeline that mutates SwiftData for a single source item.
@MainActor
protocol ProcessingPipeline: AnyObject {
    func loadSource(id: UUID) throws -> SourceItem?
    func markQueued(_ source: SourceItem) throws
    func markProcessing(_ source: SourceItem) throws
    func markFailed(_ source: SourceItem, message: String) throws
    func applyOCR(_ source: SourceItem, text: String, contentHash: String?, thumbnailFilename: String?) throws
    func flagPossibleDuplicate(_ source: SourceItem) throws
    func replaceDrafts(for source: SourceItem, from response: AIExtractionResponse) throws
    func markAwaitingReview(_ source: SourceItem) throws
    func fetchCandidatesForDuplicateCheck(excluding id: UUID) throws -> [SourceItem]
}

@MainActor
final class SwiftDataProcessingPipeline: ProcessingPipeline {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func loadSource(id: UUID) throws -> SourceItem? {
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.id == id }
        )
        return try modelContext.fetch(descriptor).first
    }

    func markQueued(_ source: SourceItem) throws {
        source.processingStatus = .queued
        source.processingErrorMessage = nil
        source.updatedAt = .now
        try modelContext.save()
    }

    func markProcessing(_ source: SourceItem) throws {
        source.processingStatus = .processing
        source.processingErrorMessage = nil
        source.updatedAt = .now
        try modelContext.save()
    }

    func markFailed(_ source: SourceItem, message: String) throws {
        source.processingStatus = .failed
        source.processingErrorMessage = message
        source.updatedAt = .now
        source.lastProcessedAt = .now
        try modelContext.save()
    }

    func applyOCR(
        _ source: SourceItem,
        text: String,
        contentHash: String?,
        thumbnailFilename: String?
    ) throws {
        source.extractedOCRText = text
        if let contentHash {
            source.contentHash = contentHash
        }
        if let thumbnailFilename {
            source.thumbnailFilename = thumbnailFilename
        }
        source.updatedAt = .now
        try modelContext.save()
    }

    func flagPossibleDuplicate(_ source: SourceItem) throws {
        source.isPossibleDuplicate = true
        source.updatedAt = .now
        try modelContext.save()
    }

    func replaceDrafts(for source: SourceItem, from response: AIExtractionResponse) throws {
        for draft in source.drafts {
            modelContext.delete(draft)
        }
        source.drafts.removeAll()

        for item in response.items {
            let draft = DraftItemMapper.makeDraft(from: item, source: source)
            modelContext.insert(draft)
            source.drafts.append(draft)
        }
        source.updatedAt = .now
        try modelContext.save()
    }

    func markAwaitingReview(_ source: SourceItem) throws {
        source.processingStatus = responseStatus(for: source)
        source.processingErrorMessage = nil
        source.lastProcessedAt = .now
        source.updatedAt = .now
        try modelContext.save()
    }

    func fetchCandidatesForDuplicateCheck(excluding id: UUID) throws -> [SourceItem] {
        let descriptor = FetchDescriptor<SourceItem>(
            predicate: #Predicate { $0.id != id }
        )
        return try modelContext.fetch(descriptor)
    }

    private func responseStatus(for source: SourceItem) -> ProcessingStatus {
        source.drafts.contains(where: \.isPendingReview) ? .awaitingReview : .completed
    }
}

@MainActor
enum DraftItemMapper {
    static func makeDraft(from item: AIExtractedItem, source: SourceItem) -> DraftItem {
        let due = item.dueDate.flatMap(DateFormatters.parseFlexibleISO)
        let start = item.eventStartDate.flatMap(DateFormatters.parseFlexibleISO)
        let end = item.eventEndDate.flatMap(DateFormatters.parseFlexibleISO)
        let inferred = item.dueDateIsInferred == true || item.dateIsInferred == true

        return DraftItem(
            sourceItemID: source.id,
            sourceItem: source,
            title: item.title,
            summaryText: item.summaryText,
            category: item.resolvedCategory,
            proposedStatus: item.resolvedProposedStatus,
            dueDate: due,
            dueDateText: item.dueDateText,
            eventStartDate: start,
            eventEndDate: end,
            locationName: item.locationName,
            address: item.address,
            organizationName: item.organizationName,
            costText: item.costText,
            eligibilityText: item.eligibilityText,
            estimatedEffortText: item.estimatedEffortText,
            applicationURLString: item.applicationURL,
            officialURLString: item.officialURL,
            officialURLProvenance: item.officialURL != nil ? .aiSuggestedQuery : nil,
            originalSourceURLString: item.originalSourceURL ?? source.originalURLString,
            originalSourceURLProvenance: (item.originalSourceURL ?? source.originalURLString) != nil ? .originalSource : nil,
            searchQuery: item.suggestedSearchQuery,
            priority: item.resolvedPriority,
            confidence: item.confidence,
            dateConfidence: item.dateConfidence,
            requiresDateConfirmation: item.requiresDateConfirmation ?? inferred,
            requiresLinkConfirmation: item.requiresLinkConfirmation ?? (item.officialURL == nil && item.suggestedSearchQuery != nil),
            reasoningSummary: item.reasoningSummary,
            evidenceText: item.evidenceText,
            suggestedCollectionNames: item.suggestedCollectionNames ?? []
        )
    }
}

actor ProcessingCoordinator {
    private var queue: [UUID] = []
    private var isPaused = false
    private var isProcessing = false
    private var rateLimitHits: [UUID: Int] = [:]
    private let maxRateLimitRequeues = 6
    private let interItemDelayNanoseconds: UInt64 = 1_250_000_000
    private let log = SiftLogger.queue

    private let mediaStore: MediaStore
    private let ocrService: any OCRService
    private let duplicateService: DuplicateDetectionService
    private let aiFactory: @Sendable () async -> any AIProcessingService
    private let pipelineFactory: @MainActor @Sendable () -> any ProcessingPipeline
    private let uploadImages: @Sendable () -> Bool

    init(
        mediaStore: MediaStore = .shared,
        ocrService: any OCRService = VisionOCRService(),
        duplicateService: DuplicateDetectionService = DuplicateDetectionService(),
        aiFactory: @escaping @Sendable () async -> any AIProcessingService,
        pipelineFactory: @escaping @MainActor @Sendable () -> any ProcessingPipeline,
        uploadImages: @escaping @Sendable () -> Bool = { true }
    ) {
        self.mediaStore = mediaStore
        self.ocrService = ocrService
        self.duplicateService = duplicateService
        self.aiFactory = aiFactory
        self.pipelineFactory = pipelineFactory
        self.uploadImages = uploadImages
    }

    func enqueue(_ sourceItemID: UUID) {
        if !queue.contains(sourceItemID) {
            queue.append(sourceItemID)
            log.info("Enqueued source item")
        }
        Task { await processNextIfNeeded() }
    }

    func pause() {
        isPaused = true
        log.info("Queue paused")
    }

    func resume() {
        isPaused = false
        log.info("Queue resumed")
        Task { await processNextIfNeeded() }
    }

    func retry(_ sourceItemID: UUID) async {
        rateLimitHits[sourceItemID] = 0
        await MainActor.run {
            let pipeline = pipelineFactory()
            if let source = try? pipeline.loadSource(id: sourceItemID) {
                try? pipeline.markQueued(source)
            }
        }
        enqueue(sourceItemID)
    }

    func processNextIfNeeded() async {
        guard !isPaused, !isProcessing else { return }
        guard !queue.isEmpty else { return }

        isProcessing = true
        let nextID = queue.removeFirst()
        defer {
            isProcessing = false
            Task { await processNextIfNeeded() }
        }

        do {
            try await process(sourceItemID: nextID)
            rateLimitHits[nextID] = nil
            // Pace OpenAI calls when bulk-importing screenshots.
            if !queue.isEmpty {
                try? await Task.sleep(nanoseconds: interItemDelayNanoseconds)
            }
        } catch let error as AIProcessingError where error == .rateLimited {
            let hits = (rateLimitHits[nextID] ?? 0) + 1
            rateLimitHits[nextID] = hits
            log.error("Rate limited while processing; re-queue attempt \(hits)")
            await MainActor.run {
                let pipeline = pipelineFactory()
                if let source = try? pipeline.loadSource(id: nextID) {
                    try? pipeline.markQueued(source)
                }
            }
            if hits <= maxRateLimitRequeues {
                if !queue.contains(nextID) {
                    queue.append(nextID)
                }
                let backoff = UInt64(min(hits, 5)) * 3_000_000_000
                try? await Task.sleep(nanoseconds: backoff)
            } else {
                await MainActor.run {
                    let pipeline = pipelineFactory()
                    if let source = try? pipeline.loadSource(id: nextID) {
                        try? pipeline.markFailed(source, message: error.localizedDescription)
                    }
                }
                rateLimitHits[nextID] = nil
            }
        } catch {
            log.error("Processing failed", error: error)
            await MainActor.run {
                let pipeline = pipelineFactory()
                if let source = try? pipeline.loadSource(id: nextID) {
                    try? pipeline.markFailed(source, message: error.localizedDescription)
                }
            }
        }
    }

    private func process(sourceItemID: UUID) async throws {
        let snapshot: SourceSnapshot? = await MainActor.run {
            let pipeline = pipelineFactory()
            guard let source = try? pipeline.loadSource(id: sourceItemID) else { return nil }
            try? pipeline.markProcessing(source)
            return SourceSnapshot(from: source)
        }
        guard let snapshot else { return }

        var ocrText = snapshot.originalText ?? ""
        var detectedURLs = snapshot.originalURLString.map { [$0] } ?? []
        var detectedEmails: [String] = []
        var contentHash = snapshot.contentHash
        var thumbnailFilename = snapshot.thumbnailFilename
        var imageDataForAI: Data?

        if let mediaName = snapshot.localMediaFilename {
            let data = try await mediaStore.loadImage(mediaName)
            contentHash = await mediaStore.contentHash(of: data)

            if thumbnailFilename == nil {
                let thumb = try await mediaStore.makeThumbnail(from: data)
                thumbnailFilename = try await mediaStore.saveImage(
                    thumb,
                    preferredName: "thumb-\(UUID().uuidString).jpg"
                )
            }

            if uploadImages() {
                imageDataForAI = try await mediaStore.resizeForAIUpload(from: data)
            }

            let ocr = try await ocrService.recognize(from: data)
            if !ocr.fullText.isEmpty {
                ocrText = ocr.fullText
            }
            detectedURLs.append(contentsOf: ocr.urls)
            detectedEmails.append(contentsOf: ocr.emails)
        }

        detectedURLs = Array(Set(detectedURLs.compactMap { URLNormalizer.normalize($0) ?? $0 }))

        let ocrTextForStore = ocrText
        let contentHashForStore = contentHash
        let thumbnailFilenameForStore = thumbnailFilename

        await MainActor.run {
            let pipeline = pipelineFactory()
            guard let source = try? pipeline.loadSource(id: sourceItemID) else { return }
            try? pipeline.applyOCR(
                source,
                text: ocrTextForStore,
                contentHash: contentHashForStore,
                thumbnailFilename: thumbnailFilenameForStore
            )
        }

        let candidates: [DuplicateCandidate] = await MainActor.run {
            let pipeline = pipelineFactory()
            let items = (try? pipeline.fetchCandidatesForDuplicateCheck(excluding: sourceItemID)) ?? []
            return items.map { DuplicateCandidate(from: $0) }
        }

        let current = DuplicateCandidate(
            id: sourceItemID,
            contentHash: contentHashForStore,
            originalURLString: snapshot.originalURLString,
            ocrText: ocrTextForStore
        )
        if duplicateService.isPossibleDuplicate(current, against: candidates) {
            await MainActor.run {
                let pipeline = pipelineFactory()
                if let source = try? pipeline.loadSource(id: sourceItemID) {
                    try? pipeline.flagPossibleDuplicate(source)
                }
            }
        }

        let ai = await aiFactory()
        let input = ProcessingInput(
            ocrText: ocrText,
            imageData: imageDataForAI,
            sourceType: snapshot.sourceType,
            timezone: DateFormatters.losAngelesTimeZone(),
            currentDate: .now,
            originalURLString: snapshot.originalURLString,
            detectedURLs: detectedURLs,
            detectedEmails: detectedEmails
        )
        let response = AIResponseValidator.validate(try await ai.analyze(input: input))

        await MainActor.run {
            let pipeline = pipelineFactory()
            guard let source = try? pipeline.loadSource(id: sourceItemID) else { return }
            try? pipeline.replaceDrafts(for: source, from: response)
            try? pipeline.markAwaitingReview(source)
        }

        log.info("Finished processing source item")
    }
}

nonisolated struct SourceSnapshot: Sendable {
    var id: UUID
    var sourceType: SourceType
    var originalText: String?
    var originalURLString: String?
    var localMediaFilename: String?
    var thumbnailFilename: String?
    var contentHash: String?

    @MainActor
    init(from source: SourceItem) {
        id = source.id
        sourceType = source.sourceType
        originalText = source.originalText
        originalURLString = source.originalURLString
        localMediaFilename = source.localMediaFilename
        thumbnailFilename = source.thumbnailFilename
        contentHash = source.contentHash
    }
}
