import SwiftUI
import Photos

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings

    @State private var page = 0
    @State private var provider = AIProvider.claude
    @State private var apiKey = ""
    @State private var isValidating = false
    @State private var statusMessage: String?
    @State private var photosStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var isImportingPhotos = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcomePage.tag(0)
                    controlPage.tag(1)
                    sourcesPage.tag(2)
                    aiPage.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .animation(.easeInOut, value: page)

                bottomBar
                    .padding(Theme.Spacing.lg)
            }
            .background(Theme.Colors.groupedBackground.ignoresSafeArea())
            .navigationTitle("Sift")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var welcomePage: some View {
        onboardingPage(
            symbol: "sparkles.rectangle.stack",
            title: "Turn saved information into action.",
            message: "Sift organizes screenshots, notes, links, places, applications, and ideas into tasks you can actually follow up on."
        )
    }

    private var controlPage: some View {
        onboardingPage(
            symbol: "checkmark.shield",
            title: "You stay in control.",
            message: "Every AI-generated item is reviewed before it becomes a task. Nothing is saved automatically."
        )
    }

    private var sourcesPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header(
                    symbol: "square.and.arrow.down.on.square",
                    title: "Connect your sources.",
                    message: "Import screenshots, enable Photos access when you are ready, and share notes into Sift from Apple Notes."
                )

                VStack(spacing: Theme.Spacing.sm) {
                    Label("Allowed screenshots import automatically after Photos access.", systemImage: "photo.on.rectangle")
                    Label("Share text, links, and images through the Share Sheet.", systemImage: "square.and.arrow.up")
                    Label("Create an Apple Shortcut to send Notes into Sift.", systemImage: "shortcut")
                }
                .font(Theme.Typography.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .siftCardStyle()

                Button {
                    Task {
                        isImportingPhotos = true
                        defer { isImportingPhotos = false }
                        photosStatus = await environment.requestPhotosAccess()
                        if photosStatus == .authorized || photosStatus == .limited {
                            await environment.handlePhotosAccessGranted(modelContext: modelContext)
                        }
                    }
                } label: {
                    if isImportingPhotos {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Label(
                            photosStatus == .authorized || photosStatus == .limited
                            ? "Photos access enabled"
                            : "Enable Photos access",
                            systemImage: "photo"
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isImportingPhotos || photosStatus == .authorized || photosStatus == .limited)
                .accessibilityHint("Optional. Allowed screenshots are imported for Inbox review.")

                Text("Photos access is optional. Selecting screenshots grants access; Sift then imports them for review. Nothing becomes a task until you approve it.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(Theme.Spacing.lg)
        }
    }

    private var aiPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header(
                    symbol: "cpu",
                    title: "Set up AI processing.",
                    message: "Add a Claude or OpenAI API key for richer extraction, or skip and use on-device OCR-only mode."
                )

                Picker("Provider", selection: $provider) {
                    ForEach(AIProvider.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(isValidating)
                .onChange(of: provider) { apiKey = "" }

                SecureField(provider.keyFieldLabel, text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(Theme.Spacing.md)
                    .background(Theme.Colors.cardBackground, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
                    .accessibilityLabel(provider.keyFieldLabel)

                if let statusMessage {
                    Text(statusMessage)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await validateAndContinue() }
                } label: {
                    if isValidating {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text("Validate and continue")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isValidating)

                Button("Skip and use OCR-only") {
                    settings.ocrOnlyMode = true
                    completeOnboarding()
                }
                .frame(maxWidth: .infinity)
                .buttonStyle(.bordered)
                .accessibilityHint("Process imports on this device without sending anything to an AI provider.")

                Text(provider.privacyNote)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(Theme.Spacing.lg)
        }
    }

    private var bottomBar: some View {
        HStack {
            if page > 0 {
                Button("Back") { page -= 1 }
                    .accessibilityLabel("Back to previous onboarding screen")
            }
            Spacer()
            if page < 3 {
                Button(page == 2 ? "Continue" : "Next") { page += 1 }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Next onboarding screen")
            }
        }
    }

    private func onboardingPage(symbol: String, title: String, message: String) -> some View {
        ScrollView {
            header(symbol: symbol, title: title, message: message)
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func header(symbol: String, title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            Text("Sift")
                .font(Theme.Typography.largeTitle)
            Text(title)
                .font(Theme.Typography.title)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(Theme.Typography.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func validateAndContinue() async {
        isValidating = true
        defer { isValidating = false }
        do {
            try await environment.validateAndSaveAPIKey(apiKey, for: provider)
            statusMessage = "API key saved."
            completeOnboarding()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func completeOnboarding() {
        settings.hasCompletedOnboarding = true
    }
}
