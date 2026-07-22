import Foundation

enum TaskStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case inbox
    case todo
    case inProgress
    case waiting
    case scheduled
    case completed
    case archived
    case expired

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .inbox: return "Inbox"
        case .todo: return "To Do"
        case .inProgress: return "In Progress"
        case .waiting: return "Waiting"
        case .scheduled: return "Scheduled"
        case .completed: return "Completed"
        case .archived: return "Archived"
        case .expired: return "Expired"
        }
    }
}
