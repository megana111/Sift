import Foundation

enum ReminderType: String, Codable, CaseIterable, Identifiable, Sendable {
    case sevenDaysBefore
    case oneDayBefore
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sevenDaysBefore: return "7 Days Before"
        case .oneDayBefore: return "1 Day Before"
        case .custom: return "Custom"
        }
    }

    /// Default offset in days before the due date, when applicable.
    var defaultDayOffset: Int? {
        switch self {
        case .sevenDaysBefore: return 7
        case .oneDayBefore: return 1
        case .custom: return nil
        }
    }
}
