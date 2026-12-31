import SwiftUI
import SwiftData

struct InboxView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case needsReview = "To Review"
        case processing = "Processing"
        case failed = "Failed"
        case dismissed = "Dismissed"
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @Environment(AppRouter.self) private var router

    @Query(sort: \DraftItem.createdAt, order: .reverse) private var drafts: [DraftItem]
    @Query(sort: \SourceItem.importedAt, order: .reverse) private var sources: [SourceItem]

    @State private var segment: Segment = .needsReview
    @State private var path = NavigationPath()
    @State private var showImport = false
    @State private var showScan = false
    @State private var showManual = false
    @State private var showPaste = false

    private var approvalService: ApprovalService {
        ApprovalService(
            notificationService: environment.notificationService,
            settings: environment.settings
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: Theme.Spacing.sm) {
                Picker("Inbox", selection: $segment) {
                    ForEach(Segment.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.Spacing.md)
                .accessibilityLabel("Inbox filter")

                content
            }
            .background(Theme.Colors.groupedBackground.ignoresSafeArea())
            .navigationTitle("Inbox")
            .navigationDestination(for: UUID.self) { draftID in
                if let draft = drafts.first(where: { $0.id == draftID }) {
                    ReviewView(draft: draft) { next in
                        var newPath = path
                        if !newPath.isEmpty { newPath.removeLast() }
                        newPath.append(next.id)
                        path = newPath
                    }
                    // New identity per draft, so confirmations and other form state never carry over.
                    .id(draftID)
                } else {
                    ContentUnavailableView("Draft unavailable", systemImage: "tray")
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Import screenshots", systemImage: "photo.on.rectangle") { showImport = true }
                        Button("Scan new screenshots", systemImage: "camera.viewfinder") { showScan = true }
                        Button("Add manually", systemImage: "square.and.pencil") { showManual = true }
                        Button("Paste text or URL", systemImage: "doc.on.clipboard") { showPaste = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add or import")
                }
            }
            .sheet(isPresented: $showImport) { NavigationStack { ImportScreenshotsView() } }
            .sheet(isPresented: $showScan) { NavigationStack { ScanScreenshotsView() } }
            .sheet(isPresented: $showManual) { NavigationStack { ManualTaskView() } }
            .sheet(isPresented: $showPaste) { NavigationStack { PasteImportView() } }
            .onChange(of: router.inboxDraftToReview) { _, draftID in
                guard let draftID else { return }
                path.append(draftID)
                router.inboxDraftToReview = nil
            }
            .task {
                if let draftID = router.inboxDraftToReview {
                    path.append(draftID)
                    router.inboxDraftToReview = nil
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch segment {
        case .needsReview:
            draftList(drafts.filter(\.isPendingReview), emptyTitle: "Inbox is clear", emptyMessage: "Imported items appear here after processing.")
        case .processing:
            sourceList(
                sources.filter { $0.processingStatus == .queued || $0.processingStatus == .processing },
                emptyTitle: "Nothing processing",
                emptyMessage: "Queued imports show up here while Sift works through them."
            )
        case .failed:
            sourceList(
                sources.filter { $0.processingStatus == .failed },
                emptyTitle: "No failures",
                emptyMessage: "Failed imports will appear here with retry options."
            )
        case .dismissed:
            draftList(drafts.filter(\.isDismissed), emptyTitle: "No dismissed items", emptyMessage: "Dismissed drafts are kept here for reference.")
        }
    }

    private func draftList(_ items: [DraftItem], emptyTitle: String, emptyMessage: String) -> some View {
        Group {
            if items.isEmpty {
                EmptyStateView(title: emptyTitle, message: emptyMessage, systemImage: "tray", actionTitle: "Import screenshots", action: { showImport = true })
            } else {
                List {
                    ForEach(items, id: \.id) { draft in
                        InboxDraftCard(
                            draft: draft,
                            onReview: { path.append(draft.id) },
                            onApprove: {
                                Task {
                                    do {
                                        _ = try await approvalService.approve(
                                            draft: draft,
                                            dateConfirmed: !draft.requiresDateConfirmation,
                                            linkConfirmed: !draft.requiresLinkConfirmation,
                                            selectedCollectionNames: draft.suggestedCollectionNames,
                                            modelContext: modelContext
                                        )
                                    } catch {
                                        environment.lastErrorMessage = error.localizedDescription
                                    }
                                }
                            },
                            onDismiss: {
                                try? approvalService.dismiss(draft: draft, modelContext: modelContext)
                            },
                            onDeleteSource: {
                                Task {
                                    if let source = draft.sourceItem ?? sources.first(where: { $0.id == draft.sourceItemID }) {
                                        try? await approvalService.deleteSource(
                                            source,
                                            modelContext: modelContext,
                                            mediaStore: environment.mediaStore
                                        )
                                    }
                                }
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func sourceList(_ items: [SourceItem], emptyTitle: String, emptyMessage: String) -> some View {
        Group {
            if items.isEmpty {
                EmptyStateView(title: emptyTitle, message: emptyMessage, systemImage: "arrow.triangle.2.circlepath")
            } else {
                List {
                    ForEach(items, id: \.id) { source in
                        InboxSourceCard(
                            source: source,
                            onRetry: { Task { await environment.retry(sourceItemID: source.id) } },
                            onDelete: {
                                Task {
                                    try? await approvalService.deleteSource(
                                        source,
                                        modelContext: modelContext,
                                        mediaStore: environment.mediaStore
                                    )
                                }
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }
}

private struct InboxDraftCard: View {
    let draft: DraftItem
    var onReview: () -> Void
    var onApprove: () -> Void
    var onDismiss: () -> Void
    var onDeleteSource: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                SourceThumbnailView(source: draft.sourceItem)
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.title.isEmpty ? "Untitled draft" : draft.title)
                        .font(Theme.Typography.headline)
                    // Wraps onto more rows instead of squashing the labels.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.xs) { badges }
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) { badges }
                    }
                    if let due = draft.dueDate {
                        Text(DateFormatter.siftMedium.string(from: due))
                            .font(Theme.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    if draft.requiresDateConfirmation || draft.hasLinkToConfirm {
                        Text(confirmationText)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.warning)
                    }
                    if let url = draft.officialURLString, !url.isEmpty {
                        Text(url)
                            .font(Theme.Typography.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            HStack {
                Button("Review", action: onReview)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Review draft")
                Button("Approve", action: onApprove)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Approve draft")
                Menu {
                    Button("Dismiss", role: .destructive, action: onDismiss)
                    Button("Delete source", role: .destructive) { confirmDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More actions")
            }
        }
        .siftCardStyle()
        .deleteSourceConfirmation(isPresented: $confirmDelete, onDelete: onDeleteSource)
    }

    @ViewBuilder
    private var badges: some View {
        CategoryChip(category: draft.category)
        PriorityBadge(priority: draft.priority)
        if !draft.isFromOCROnly { ConfidenceBadge(confidence: draft.confidence) }
    }

    private var confirmationText: String {
        var parts: [String] = []
        if draft.requiresDateConfirmation { parts.append("Confirm date") }
        if draft.hasLinkToConfirm { parts.append("Confirm link") }
        return parts.joined(separator: " · ")
    }
}

private struct InboxSourceCard: View {
    let source: SourceItem
    var onRetry: () -> Void
    var onDelete: () -> Void

    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                SourceThumbnailView(source: source)
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.sourceType.displayName)
                        .font(Theme.Typography.headline)
                    Text(source.processingStatus.displayName)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                    if let error = source.processingErrorMessage, !error.isEmpty {
                        Text(error)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Colors.danger)
                            .lineLimit(2)
                    }
                }
                Spacer()
            }
            HStack {
                if source.processingStatus == .failed {
                    Button("Retry", action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel("Retry processing")
                }
                Button("Delete", role: .destructive) { confirmDelete = true }
                    .buttonStyle(.bordered)
            }
        }
        .siftCardStyle()
        .deleteSourceConfirmation(isPresented: $confirmDelete, onDelete: onDelete)
    }
}

extension View {
    func deleteSourceConfirmation(isPresented: Binding<Bool>, onDelete: @escaping () -> Void) -> some View {
        confirmationDialog("Delete this import?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Delete import", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its image and any drafts are deleted too. Tasks you already saved are kept. This can't be undone.")
        }
    }
}
