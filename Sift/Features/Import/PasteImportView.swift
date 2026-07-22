import SwiftUI
import SwiftData
import UIKit

struct PasteImportView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment

    @State private var text = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                TextField("Paste text or URL", text: $text, axis: .vertical)
                    .lineLimit(6...12)
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Paste text or URL")
                Button("Paste from clipboard") {
                    if let clipboard = UIPasteboard.general.string {
                        text = clipboard
                    }
                }
                .accessibilityLabel("Paste from clipboard")
            }

            if let errorMessage {
                Section { ErrorBanner(message: errorMessage, dismiss: { self.errorMessage = nil }) }
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    if isSaving {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Add to Sift")
                            .frame(maxWidth: .infinity)
                    }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                .accessibilityLabel("Add pasted content to Sift")
            } footer: {
                Text("Creates a source item and adds it to the processing queue.")
            }
        }
        .navigationTitle("Paste")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = URL(string: trimmed)
            let urlString = (url?.scheme != nil) ? trimmed : nil
            _ = try await environment.importPastedText(trimmed, urlString: urlString, modelContext: modelContext)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
