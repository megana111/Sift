import Foundation

enum ItemCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case application
    case event
    case place
    case product
    case content
    case task

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .application: return "Application"
        case .event: return "Event"
        case .place: return "Place"
        case .product: return "Product"
        case .content: return "Content"
        case .task: return "Task"
        }
    }

    var iconName: String {
        switch self {
        case .application: return "doc.text.fill"
        case .event: return "calendar"
        case .place: return "mappin.and.ellipse"
        case .product: return "bag.fill"
        case .content: return "play.rectangle.fill"
        case .task: return "checklist"
        }
    }
}
