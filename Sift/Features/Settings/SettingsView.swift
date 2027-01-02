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
    @State private var isValidating = false
    @State private var statusMessage: String?
    @State private var showDeleteConfirm = false
    @State private var exportURL: URL?
    @State private var showExporter = false

    var body: some View {
        @Bindable var settings = settings

        Form {
            aiSection($settings)
            if settings.searchAPIKeyConfigured { savedSearchKeySection }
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
        let provider = settings.wrappedValue.aiProvider
        let hasKey = environment.providersWithKey.contains(provider)
        Section("AI") {
            Picker("Provider", selection: settings.aiProvider) {
                ForEach(AIProvider.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(isValidating)
            // A half-typed key must never go to the other provider.
            .onChange(of: provider) { apiKey = "" }

            SecureField(provider.keyFieldLabel, text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(provider.keyFieldLabel)

            HStack {
                Button("Validate key") {
                    Task { await validateKey(for: provider) }
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isValidating)
                .accessibilityLabel("Validate API key")

                if isValidating { ProgressView() }

                Spacer()

                if hasKey {
                    Button("Delete key", role: .destructive) {
                        Task {
                            try? await environment.deleteAPIKey(for: provider)
                            apiKey = ""
                            statusMessage = "API key removed."
                        }
                    }
                    .accessibilityLabel("Delete API key")
                }
            }

            Picker("Model", selection: provider == .claude ? settings.claudeModel : settings.preferredAIModel) {
                ForEach(provider.models) { Text($0.name).tag($0.id) }
            }

            Toggle("Upload images to AI", isOn: settings.uploadImagesToAI)
            Toggle("OCR-only mode", isOn: settings.ocrOnlyMode)

            Text(hasKey
                 ? "A \(provider.displayName) API key is saved in Keychain."
                 : "No \(provider.displayName) API key saved, so Sift uses on-device OCR only.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Official-link search isn't connected yet, so its settings stay hidden.
    /// A key saved by an earlier build can still be removed here.
    private var savedSearchKeySection: some View {
        Section("Search") {
            Text("Official-link search isn't available yet, so your saved search key isn't used.")
                .font(Theme.Typography.caption)
                .foregroundStyle(.secondary)
            Button("Delete search key", role: .destructive) {
                Task {
                    do {
                        try await environment.deleteSearchAPIKey()
                        statusMessage = "Search key removed."
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
            }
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
            Text(settings.aiProvider.privacyNote)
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

    private func validateKey(for provider: AIProvider) async {
        isValidating = true
        defer { isValidating = false }
        do {
            try await environment.validateAndSaveAPIKey(apiKey, for: provider)
            statusMessage = "API key validated and saved."
            apiKey = ""
            await environment.refreshKeyStatus()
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
