import Foundation
import Observation

/// UserDefaults-backed app settings for non-secret preferences.
@Observable
final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults: UserDefaults
    private enum Key {
        static let hasCompletedOnboarding = "sift.hasCompletedOnboarding"
        static let aiProvider = "sift.aiProvider"
        static let claudeModel = "sift.claudeModel"
        static let preferredAIModel = "sift.preferredAIModel"
        static let uploadImagesToAI = "sift.uploadImagesToAI"
        static let ocrOnlyMode = "sift.ocrOnlyMode"
        static let autoCheckScreenshotsOnLaunch = "sift.autoCheckScreenshotsOnLaunch"
        static let lastScreenshotScanDate = "sift.lastScreenshotScanDate"
        static let mediaRetentionPolicy = "sift.mediaRetentionPolicy"
        static let defaultReminderDays = "sift.defaultReminderDays"
        static let disableAutomaticLinkSearch = "sift.disableAutomaticLinkSearch"
        static let searchAPIKeyConfigured = "sift.searchAPIKeyConfigured"
        static let hasImportedAccessibleScreenshots = "sift.hasImportedAccessibleScreenshots"
        static let autoImportScreenshotsOnAccess = "sift.autoImportScreenshotsOnAccess"
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    var aiProvider: AIProvider {
        didSet { defaults.set(aiProvider.rawValue, forKey: Key.aiProvider) }
    }

    var hasChosenAIProvider: Bool { defaults.string(forKey: Key.aiProvider) != nil }

    var claudeModel: String {
        didSet { defaults.set(claudeModel, forKey: Key.claudeModel) }
    }

    /// The OpenAI model. Keeps its original name so saved choices still load.
    var preferredAIModel: String {
        didSet { defaults.set(preferredAIModel, forKey: Key.preferredAIModel) }
    }

    var uploadImagesToAI: Bool {
        didSet { defaults.set(uploadImagesToAI, forKey: Key.uploadImagesToAI) }
    }

    var ocrOnlyMode: Bool {
        didSet { defaults.set(ocrOnlyMode, forKey: Key.ocrOnlyMode) }
    }

    var autoCheckScreenshotsOnLaunch: Bool {
        didSet { defaults.set(autoCheckScreenshotsOnLaunch, forKey: Key.autoCheckScreenshotsOnLaunch) }
    }

    var lastScreenshotScanDate: Date? {
        didSet { defaults.set(lastScreenshotScanDate, forKey: Key.lastScreenshotScanDate) }
    }

    var mediaRetentionPolicy: MediaRetentionPolicy {
        didSet { defaults.set(mediaRetentionPolicy.rawValue, forKey: Key.mediaRetentionPolicy) }
    }

    var defaultReminderDays: [Int] {
        didSet { defaults.set(defaultReminderDays, forKey: Key.defaultReminderDays) }
    }

    var disableAutomaticLinkSearch: Bool {
        didSet { defaults.set(disableAutomaticLinkSearch, forKey: Key.disableAutomaticLinkSearch) }
    }

    /// Flag only — the actual search API key belongs in Keychain.
    var searchAPIKeyConfigured: Bool {
        didSet { defaults.set(searchAPIKeyConfigured, forKey: Key.searchAPIKeyConfigured) }
    }

    /// True after Sift has run an accessible-screenshot import at least once.
    var hasImportedAccessibleScreenshots: Bool {
        didSet { defaults.set(hasImportedAccessibleScreenshots, forKey: Key.hasImportedAccessibleScreenshots) }
    }

    /// When Photos access is granted, import accessible screenshots automatically.
    var autoImportScreenshotsOnAccess: Bool {
        didSet { defaults.set(autoImportScreenshotsOnAccess, forKey: Key.autoImportScreenshotsOnAccess) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        self.aiProvider = defaults.string(forKey: Key.aiProvider).flatMap(AIProvider.init) ?? .claude
        // A model that is no longer offered falls back to the default.
        let claudeModels = AIProvider.claude.models.map(\.id)
        self.claudeModel = defaults.string(forKey: Key.claudeModel).flatMap { claudeModels.contains($0) ? $0 : nil }
            ?? claudeModels[0]
        self.preferredAIModel = defaults.string(forKey: Key.preferredAIModel) ?? "gpt-4o-mini"
        self.uploadImagesToAI = defaults.object(forKey: Key.uploadImagesToAI) as? Bool ?? true
        self.ocrOnlyMode = defaults.bool(forKey: Key.ocrOnlyMode)
        self.autoCheckScreenshotsOnLaunch = defaults.object(forKey: Key.autoCheckScreenshotsOnLaunch) as? Bool ?? true
        self.lastScreenshotScanDate = defaults.object(forKey: Key.lastScreenshotScanDate) as? Date

        if let raw = defaults.string(forKey: Key.mediaRetentionPolicy),
           let policy = MediaRetentionPolicy(rawValue: raw) {
            self.mediaRetentionPolicy = policy
        } else {
            self.mediaRetentionPolicy = .default
        }

        // An empty array is a real choice (both reminders off), so only fall back when nothing is stored.
        if let days = defaults.array(forKey: Key.defaultReminderDays) as? [Int] {
            self.defaultReminderDays = days
        } else {
            self.defaultReminderDays = [7, 1]
        }

        self.disableAutomaticLinkSearch = defaults.bool(forKey: Key.disableAutomaticLinkSearch)
        self.searchAPIKeyConfigured = defaults.bool(forKey: Key.searchAPIKeyConfigured)
        self.hasImportedAccessibleScreenshots = defaults.bool(forKey: Key.hasImportedAccessibleScreenshots)
        self.autoImportScreenshotsOnAccess = defaults.object(forKey: Key.autoImportScreenshotsOnAccess) as? Bool ?? true
    }

    func resetScreenshotScanHistory() {
        lastScreenshotScanDate = nil
        hasImportedAccessibleScreenshots = false
    }

    func resetOnboarding() {
        hasCompletedOnboarding = false
    }
}

/// Backward-compatible alias matching the product naming.
typealias AppSettings = SettingsStore
