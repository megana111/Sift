import AppIntents
import Foundation

struct AddTextToSiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Text to Sift"
    static var description = IntentDescription("Saves plain text into Sift for later processing.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Title")
    var title: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try SharePayloadWriter.write(
            text: text,
            title: title,
            urlString: nil,
            sourceTypeHint: "sharedText",
            sourceApplication: "AppIntent"
        )
        return .result(dialog: "Saved to Sift.")
    }
}

struct AddURLToSiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Add URL to Sift"
    static var description = IntentDescription("Saves a URL into Sift for later processing.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "URL")
    var url: URL

    @Parameter(title: "Title")
    var title: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try SharePayloadWriter.write(
            text: nil,
            title: title,
            urlString: url.absoluteString,
            sourceTypeHint: "url",
            sourceApplication: "AppIntent"
        )
        return .result(dialog: "URL saved to Sift.")
    }
}

struct AddNoteToSiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Note to Sift"
    static var description = IntentDescription("Saves note text into Sift. Use with Shortcuts after selecting note content.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Note Text")
    var noteText: String

    @Parameter(title: "Title")
    var title: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try SharePayloadWriter.write(
            text: noteText,
            title: title,
            urlString: nil,
            sourceTypeHint: "note",
            sourceApplication: "NotesViaShortcut"
        )
        return .result(dialog: "Note saved to Sift.")
    }
}

struct ProcessSiftInboxIntent: AppIntent {
    static var title: LocalizedStringResource = "Process Sift Inbox"
    static var description = IntentDescription("Opens Sift and resumes inbox processing.")
    static var openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult & ProvidesDialog {
        UserDefaults(suiteName: "group.com.siftapp.ios")?.set(true, forKey: "sift.requestProcessInbox")
        return .result(dialog: "Opening Sift to process your inbox.")
    }
}

struct SiftAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddTextToSiftIntent(),
            phrases: [
                "Add text to \(.applicationName)",
                "Save text in \(.applicationName)"
            ],
            shortTitle: "Add Text",
            systemImageName: "text.badge.plus"
        )
        AppShortcut(
            intent: AddURLToSiftIntent(),
            phrases: [
                "Add URL to \(.applicationName)",
                "Save link in \(.applicationName)"
            ],
            shortTitle: "Add URL",
            systemImageName: "link.badge.plus"
        )
        AppShortcut(
            intent: AddNoteToSiftIntent(),
            phrases: [
                "Add note to \(.applicationName)",
                "Save note in \(.applicationName)"
            ],
            shortTitle: "Add Note",
            systemImageName: "note.text.badge.plus"
        )
        AppShortcut(
            intent: ProcessSiftInboxIntent(),
            phrases: [
                "Process \(.applicationName) inbox"
            ],
            shortTitle: "Process Inbox",
            systemImageName: "tray"
        )
    }
}

enum SharePayloadWriter {
    static let appGroupID = "group.com.siftapp.ios"

    struct Payload: Codable {
        var id: UUID
        var createdAt: Date
        var sourceApplication: String?
        var title: String?
        var text: String?
        var urlString: String?
        var imageFilename: String?
        var sourceTypeHint: String
    }

    static func write(
        text: String?,
        title: String?,
        urlString: String?,
        sourceTypeHint: String,
        sourceApplication: String?
    ) throws {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) else {
            throw NSError(domain: "Sift", code: 1, userInfo: [NSLocalizedDescriptionKey: "App Group unavailable"])
        }
        let folder = container.appendingPathComponent("PendingImports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let payload = Payload(
            id: UUID(),
            createdAt: Date(),
            sourceApplication: sourceApplication,
            title: title,
            text: text,
            urlString: urlString,
            imageFilename: nil,
            sourceTypeHint: sourceTypeHint
        )
        let data = try JSONEncoder().encode(payload)
        try data.write(to: folder.appendingPathComponent("\(payload.id.uuidString).json"), options: [.atomic])
    }
}
