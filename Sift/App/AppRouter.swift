import Foundation
import Observation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case dashboard
    case inbox
    case today
    case tasks
    case collections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .inbox: return "Inbox"
        case .today: return "Today"
        case .tasks: return "Tasks"
        case .collections: return "Collections"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "rectangle.grid.2x2"
        case .inbox: return "tray"
        case .today: return "sun.max"
        case .tasks: return "checklist"
        case .collections: return "square.grid.2x2"
        }
    }
}

@Observable
@MainActor
final class AppRouter {
    var selectedTab: AppTab = .dashboard
    var inboxDraftToReview: UUID?
    var taskToOpen: UUID?
    var collectionToOpen: UUID?

    func openInboxForReview(draftID: UUID? = nil) {
        selectedTab = .inbox
        inboxDraftToReview = draftID
    }

    func openTasks(taskID: UUID? = nil) {
        selectedTab = .tasks
        taskToOpen = taskID
    }

    func openCollection(collectionID: UUID) {
        selectedTab = .collections
        collectionToOpen = collectionID
    }

    func openToday() {
        selectedTab = .today
    }
}
