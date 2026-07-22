import Foundation

enum MediaRetentionPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case always
    case untilCompletion
    case askEachTime
    case neverAfterExtraction

    var id: String { rawValue }

    static let `default`: MediaRetentionPolicy = .always

    var displayName: String {
        switch self {
        case .always: return "Always"
        case .untilCompletion: return "Until Task Completion"
        case .askEachTime: return "Ask Each Time"
        case .neverAfterExtraction: return "Never After Extraction"
        }
    }
}
