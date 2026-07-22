import Foundation

enum ProcessingStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case queued
    case processing
    case awaitingReview
    case completed
    case failed
    case dismissed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .queued: return "Queued"
        case .processing: return "Processing"
        case .awaitingReview: return "Awaiting Review"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .dismissed: return "Dismissed"
        }
    }
}
