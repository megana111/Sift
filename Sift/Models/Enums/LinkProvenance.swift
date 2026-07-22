import Foundation

enum LinkProvenance: String, Codable, CaseIterable, Identifiable, Sendable {
    case originalSource
    case visibleInSource
    case officialSearchResult
    case userEntered
    case aiSuggestedQuery

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .originalSource: return "Original Source"
        case .visibleInSource: return "Visible in Source"
        case .officialSearchResult: return "Official Search Result"
        case .userEntered: return "User Entered"
        case .aiSuggestedQuery: return "AI Suggested Query"
        }
    }
}
