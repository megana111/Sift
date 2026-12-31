import Foundation

enum SourceType: String, Codable, CaseIterable, Identifiable, Sendable {
    case screenshot
    case photo
    case note
    case sharedText
    case url
    case sharedImage

    var id: String { rawValue }

    var isImage: Bool {
        switch self {
        case .screenshot, .photo, .sharedImage: return true
        case .note, .sharedText, .url: return false
        }
    }

    var displayName: String {
        switch self {
        case .screenshot: return "Screenshot"
        case .photo: return "Photo"
        case .note: return "Note"
        case .sharedText: return "Shared Text"
        case .url: return "URL"
        case .sharedImage: return "Shared Image"
        }
    }
}
