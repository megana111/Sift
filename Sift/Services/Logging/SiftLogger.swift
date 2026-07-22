import Foundation
import OSLog

/// Thin OSLog wrapper. Never log secrets, API keys, OCR text, or request bodies.
nonisolated enum SiftLogCategory: String, Sendable {
    case app
    case queue
    case ai
    case photos
    case ocr
    case storage
    case keychain
    case search
    case notifications
    case imports
    case duplicates
}

nonisolated struct SiftLogger: Sendable {
    private let logger: Logger

    init(category: SiftLogCategory) {
        self.logger = Logger(subsystem: "com.megana.sift", category: category.rawValue)
    }

    static let app = SiftLogger(category: .app)
    static let queue = SiftLogger(category: .queue)
    static let ai = SiftLogger(category: .ai)
    static let photos = SiftLogger(category: .photos)
    static let ocr = SiftLogger(category: .ocr)
    static let storage = SiftLogger(category: .storage)
    static let keychain = SiftLogger(category: .keychain)
    static let search = SiftLogger(category: .search)
    static let notifications = SiftLogger(category: .notifications)
    static let imports = SiftLogger(category: .imports)
    static let duplicates = SiftLogger(category: .duplicates)

    func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }

    func warning(_ message: String) {
        logger.warning("\(message, privacy: .public)")
    }

    func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }

    /// Prefer over logging raw errors that may embed sensitive payloads.
    func error(_ message: String, error: Error) {
        logger.error("\(message, privacy: .public): \(String(describing: type(of: error)), privacy: .public)")
    }
}
