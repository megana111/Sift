import SwiftUI
import PhotosUI
import SwiftData

struct ImportScreenshotsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var progress: Double = 0
    @State private var importedCount = 0
    @State private var errorMessage: String?
    @State private var isCancelled = false

    var body: some View {
        Form {
            Section {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: 50,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Label("Choose screenshots", systemImage: "photo.on.rectangle")
                }
                .disabled(isImporting)
                .accessibilityLabel("Choose screenshots from Photos")

                if !pickerItems.isEmpty {
                    Text("\(pickerItems.count) selected")
                        .foregroundStyle(.secondary)
                }
            }

            if isImporting {
                Section("Progress") {
                    ProgressView(value: progress)
                    Text("Imported \(importedCount) of \(pickerItems.count)")
                        .font(Theme.Typography.caption)
                    Button("Cancel", role: .destructive) {
                        isCancelled = true
                    }
                }
            }

            if let errorMessage {
                Section {
                    ErrorBanner(message: errorMessage, dismiss: { self.errorMessage = nil })
                }
            }

            Section {
                Button {
                    Task { await importSelected() }
                } label: {
                    if isImporting {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Import and enqueue")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(pickerItems.isEmpty || isImporting)
                .accessibilityLabel("Import and enqueue selected screenshots")
            } footer: {
                Text("Images are copied into Sift storage and processed one at a time.")
            }
        }
        .navigationTitle("Import")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
                    .disabled(isImporting)
            }
        }
    }

    private func importSelected() async {
        isImporting = true
        isCancelled = false
        importedCount = 0
        progress = 0
        defer { isImporting = false }

        let total = max(pickerItems.count, 1)
        do {
            for (index, item) in pickerItems.enumerated() {
                if isCancelled { break }
                let data = try await environment.screenshotImportService.loadImageData(from: item)
                _ = try await environment.importImageData(data, sourceType: .screenshot, modelContext: modelContext)
                importedCount += 1
                progress = Double(index + 1) / Double(total)
            }
            if !isCancelled {
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
