import SwiftUI

struct RootTabView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            DashboardView()
                .tabItem {
                    Label(AppTab.dashboard.title, systemImage: AppTab.dashboard.systemImage)
                }
                .tag(AppTab.dashboard)
                .accessibilityLabel("Dashboard tab")

            InboxView()
                .tabItem {
                    Label(AppTab.inbox.title, systemImage: AppTab.inbox.systemImage)
                }
                .tag(AppTab.inbox)
                .accessibilityLabel("Inbox tab")

            TodayView()
                .tabItem {
                    Label(AppTab.today.title, systemImage: AppTab.today.systemImage)
                }
                .tag(AppTab.today)
                .accessibilityLabel("Today tab")

            TasksView()
                .tabItem {
                    Label(AppTab.tasks.title, systemImage: AppTab.tasks.systemImage)
                }
                .tag(AppTab.tasks)
                .accessibilityLabel("Tasks tab")

            CollectionsView()
                .tabItem {
                    Label(AppTab.collections.title, systemImage: AppTab.collections.systemImage)
                }
                .tag(AppTab.collections)
                .accessibilityLabel("Collections tab")
        }
        .tint(Theme.Colors.accent)
    }
}

#Preview {
    RootTabView()
        .environment(AppEnvironment())
        .environment(AppRouter())
        .environment(SettingsStore.shared)
}
