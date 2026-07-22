import SwiftUI
import SwiftData

@main
struct SiftApp: App {
    @State private var environment: AppEnvironment

    init() {
        _environment = State(initialValue: AppEnvironment())
    }

    var body: some Scene {
        WindowGroup {
            RootContentView()
                .environment(environment)
                .environment(environment.router)
                .environment(environment.settings)
                .modelContainer(environment.modelContainer)
        }
    }
}

private struct RootContentView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(SettingsStore.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if settings.hasCompletedOnboarding {
                RootTabView()
            } else {
                OnboardingView()
            }
        }
        .task {
            await environment.performLaunchTasks(modelContext: modelContext)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await environment.ingestPendingSharePayloads(modelContext: modelContext)
                if environment.hasPhotosAccess {
                    if settings.autoCheckScreenshotsOnLaunch {
                        await environment.refreshNewScreenshotCount()
                    }
                    if settings.autoImportScreenshotsOnAccess, !settings.hasImportedAccessibleScreenshots {
                        await environment.handlePhotosAccessGranted(modelContext: modelContext)
                    }
                }
                await environment.processNextIfNeeded()
            }
        }
    }
}
