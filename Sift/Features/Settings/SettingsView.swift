import SwiftUI
import SwiftData
import UserNotifications
import Photos
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings

    @State private var apiKey = ""
    @State private var searchAPIKey = ""
    @State private var isValidating = false
    @State private var isValidatingSearch = false
    @State private var statusMessage: String?
    @State private var showDeleteConfirm = false
    @State private var exportURL: URL?
    @State private var showExporter = false

    private let models = ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini", "gpt-4.1"]

    var body: some View {
        @Bindable var settings = settings

        Form {
            aiSection($settings)
            searchSection($settings)
            importSection($settings)
            notificationSection($settings)
            privacySection
            aboutSection

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            await environment.refreshKeyStatus()
        }
        .confirmationDialog(
            "Delete all app data?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete everything", role: .destructive) {
                Task {
                    do {
                        try await environment.deleteAllData(modelContext: modelContext)
                        statusMessage = "All local data deleted."
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showExporter) {
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Share export", systemImage: "square.and.arrow.up")
                }
                .padding()
                .presentationDetents([.medium])
            }
        }
    }

    @ViewBuilder
    private func aiSection(_ settings: Bindable<SettingsStore>) -> some View {
        Section("AI") {
            SecureField("OpenAI API key", text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("OpenAI API key")

            HStack {
                Button("Validate key") {
                    Task { await validateKey() }
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isValidating)
                .accessibilityLabel("Validate API key")

                if isValidating { ProgressView() }

                Spacer()

                if environment.hasOpenAIKey {
                    Button("Delete key", role: .destructive) {
                        Task {
                            try? await environment.deleteAPIKey()
                            apiKey = ""
                            statusMessage = "API key removed."
                        }
                    }
                    .accessibilityLabel("Delete API key")
                }
            }

            Picker("Preferred model", selection: settings.preferredAIModel) {
                ForEach(models, id: \.self) { Text($0).tag($0) }
            }

            Toggle("Upload images to AI", isOn: settings.uploadImagesToAI)
            Toggle("OCR-only mode", isOn: settings.ocrOnlyMode)

            Text(environment.hasOpenAIKey
                 ? "An API key is saved in Keychain."
                 : "No API key configured. OCR-only mode uses on-device text only.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func searchSection(_ settings: Bindable<SettingsStore>) -> some View {
        Section("Search") {
            SecureField("Search API key", text: $searchAPIKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Search API key")

            HStack {
                Button("Save search key") {
                    Task {
                        do {
                            try await environment.saveSearchAPIKey(searchAPIKey)
                            statusMessage = "Search key saved."
                            searchAPIKey = ""
                        } catch {
                            statusMessage = error.localizedDescription
                        }
                    }
                }
                .disabled(searchAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("Test connection") {
                    Task { await testSearch() }
                }
                .disabled(isValidatingSearch)

                if settings.searchAPIKeyConfigured.wrappedValue {
                    Button("Delete", role: .destructive) {
                        Task {
                            try? await environment.deleteSearchAPIKey()
                            statusMessage = "Search key removed."
                        }
                    }
                }
            }

            Toggle("Disable automatic official-link search", isOn: settings.disableAutomaticLinkSearch)
        }
    }

    @ViewBuilder
    private func importSection(_ settings: Bindable<SettingsStore>) -> some View {
        Section("Import") {
            Toggle("Auto-check screenshots on launch", isOn: settings.autoCheckScreenshotsOnLaunch)
            Toggle("Auto-import when Photos access is granted", isOn: settings.autoImportScreenshotsOnAccess)

            if let last = settings.lastScreenshotScanDate.wrappedValue {
                LabeledContent("Last screenshot scan", value: DateFormatter.siftMediumDateTime.string(from: last))
            } else {
                Text("Screenshot scan history is empty.")
                    .foregroundStyle(.secondary)
            }

            Button("Import accessible screenshots now") {
                Task {
                    do {
                        let imported = try await environment.importAccessibleScreenshots(modelContext: modelContext)
                        statusMessage = imported > 0
                            ? "Imported \(imported) screenshots. Review drafts in Inbox."
                            : "No screenshots found to import."
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
            }
            .disabled(environment.isImportingScreenshots)
            .accessibilityLabel("Import accessible screenshots now")

            Button("Reset screenshot scan history") {
                settings.wrappedValue.resetScreenshotScanHistory()
                statusMessage = "Scan history cleared."
                Task { await environment.refreshNewScreenshotCount() }
            }

            Picker("Original media retention", selection: settings.mediaRetentionPolicy) {
                ForEach(MediaRetentionPolicy.allCases) { policy in
                    Text(policy.displayName).tag(policy)
                }
            }
        }
    }

    @ViewBuilder
    private func notificationSection(_ settings: Bindable<SettingsStore>) -> some View {
        Section("Notifications") {
            LabeledContent("Permission", value: permissionLabel)

            Button("Request permission") {
                Task {
                    _ = await environment.notificationService.requestAuthorization()
                    await environment.refreshKeyStatus()
                }
            }
            .accessibilityLabel("Request notification permission")

            if environment.notificationAuthorizationStatus == .denied {
                Button("Open System Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }

            Toggle("Remind 7 days before", isOn: Binding(
                get: { settings.defaultReminderDays.wrappedValue.contains(7) },
                set: { enabled in
                    var days = settings.defaultReminderDays.wrappedValue.filter { $0 != 7 }
                    if enabled { days.append(7) }
                    settings.defaultReminderDays.wrappedValue = days.sorted(by: >)
                }
            ))
            Toggle("Remind 1 day before", isOn: Binding(
                get: { settings.defaultReminderDays.wrappedValue.contains(1) },
                set: { enabled in
                    var days = settings.defaultReminderDays.wrappedValue.filter { $0 != 1 }
                    if enabled { days.append(1) }
                    settings.defaultReminderDays.wrappedValue = days.sorted(by: >)
                }
            ))
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Text("OCR runs on your device. Content is sent to your AI provider only when an API key is configured and image upload is enabled.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)

            Button("Export data as JSON") {
                Task { await exportData() }
            }
            .accessibilityLabel("Export data as JSON")

            Button("Delete all app data", role: .destructive) {
                showDeleteConfirm = true
            }
            .accessibilityLabel("Delete all app data")
        }
    }

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("App", value: "Sift")
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            LabeledContent("Build", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")
            Text("Sift keeps your screenshots, notes, and extracted tasks on this device. Secrets are stored in Keychain.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var permissionLabel: String {
        switch environment.notificationAuthorizationStatus {
        case .authorized: return "Authorized"
        case .denied: return "Denied"
        case .notDetermined: return "Not determined"
        case .provisional: return "Provisional"
        case .ephemeral: return "Ephemeral"
        @unknown default: return "Unknown"
        }
    }

    private func validateKey() async {
        isValidating = true
        defer { isValidating = false }
        do {
            _ = try await environment.validateAPIKey(apiKey)
            statusMessage = "API key validated and saved."
            apiKey = ""
            await environment.refreshKeyStatus()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func testSearch() async {
        isValidatingSearch = true
        defer { isValidatingSearch = false }
        do {
            let results = try await environment.webSearchService.search(
                query: "OpenAI",
                organizationHint: "OpenAI"
            )
            statusMessage = results.isEmpty ? "Search connected, no results." : "Search connected (\(results.count) results)."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func exportData() async {
        do {
            let data = try environment.exportAllDataJSON(modelContext: modelContext)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sift-export.json")
            try data.write(to: url, options: .atomic)
            exportURL = url
            showExporter = true
            statusMessage = "Export ready."
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
