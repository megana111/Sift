import SwiftUI
import SwiftData
import Photos

struct ScanScreenshotsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings

    @State private var assets: [ScreenshotAsset] = []
    @State private var selected: Set<String> = []
    @State private var isLoading = false
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("New screenshots", value: "\(assets.count)")
                if let last = settings.lastScreenshotScanDate {
                    LabeledContent("Last scan", value: DateFormatter.siftMediumDateTime.string(from: last))
                } else {
                    Text("No previous scan.")
                        .foregroundStyle(.secondary)
                }
                Button("Scan now") {
                    Task { await scan() }
                }
                .disabled(isLoading || isImporting)
                .accessibilityLabel("Scan for new screenshots")
            }

            if isLoading {
                Section { ProgressView("Scanning…") }
            }

            if !assets.isEmpty {
                Section("Select") {
                    Button(selected.count == assets.count ? "Deselect all" : "Select all") {
                        if selected.count == assets.count {
                            selected.removeAll()
                        } else {
                            selected = Set(assets.map(\.localIdentifier))
                        }
                    }
                    ForEach(assets) { asset in
                        Toggle(isOn: Binding(
                            get: { selected.contains(asset.localIdentifier) },
                            set: { enabled in
                                if enabled { selected.insert(asset.localIdentifier) }
                                else { selected.remove(asset.localIdentifier) }
                            }
                        )) {
                            VStack(alignment: .leading) {
                                Text("Screenshot")
                                if let date = asset.creationDate {
                                    Text(DateFormatter.siftMediumDateTime.string(from: date))
                                        .font(Theme.Typography.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            if let errorMessage {
                Section { ErrorBanner(message: errorMessage, dismiss: { self.errorMessage = nil }) }
            }
            if let statusMessage {
                Section { Text(statusMessage).foregroundStyle(.secondary) }
            }

            Section {
                Button {
                    Task { await importSelected() }
                } label: {
                    if isImporting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Import selected (\(selected.count))")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(selected.isEmpty || isImporting)
                .accessibilityLabel("Import selected screenshots")
            }
        }
        .navigationTitle("Scan")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
        .task { await scan() }
    }

    private func scan() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let status = environment.photosAuthorizationStatus()
            if status == .notDetermined {
                _ = await environment.requestPhotosAccess()
            }
            assets = try await environment.fetchNewScreenshots()
            selected = Set(assets.map(\.localIdentifier))
            statusMessage = assets.isEmpty ? "No new screenshots found." : nil
            await environment.refreshNewScreenshotCount()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importSelected() async {
        isImporting = true
        defer { isImporting = false }
        do {
            let chosen = assets.filter { selected.contains($0.localIdentifier) }
            let count = try await environment.importScreenshotAssets(chosen, modelContext: modelContext)
            statusMessage = "Imported \(count) screenshots."
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
