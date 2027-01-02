import Foundation
import Security

nonisolated enum KeychainKey: String, Sendable {
    case anthropicAPIKey
    case openaiAPIKey
    case searchAPIKey
}

nonisolated enum KeychainStoreError: Error, LocalizedError, Sendable, Equatable {
    case unexpectedStatus(OSStatus)
    case dataConversionFailed
    case itemNotFound
    case duplicateItem
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain error (status \(status))."
        case .dataConversionFailed:
            return "Could not convert keychain data."
        case .itemNotFound:
            return "Keychain item not found."
        case .duplicateItem:
            return "Keychain item already exists."
        case .encodingFailed:
            return "Could not encode value for keychain."
        }
    }
}

protocol KeychainStoreProtocol: Sendable {
    func save(_ value: String, for key: KeychainKey) async throws
    func load(_ key: KeychainKey) async throws -> String?
    func delete(_ key: KeychainKey) async throws
    func hasValue(for key: KeychainKey) async -> Bool
}

actor KeychainStore: KeychainStoreProtocol {
    static let shared = KeychainStore()

    private let service: String
    private let log = SiftLogger.keychain

    init(service: String = "com.megana.sift") {
        self.service = service
    }

    func save(_ value: String, for key: KeychainKey) async throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainStoreError.encodingFailed
        }

        let query = baseQuery(for: key)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess {
            log.info("Updated keychain item for \(key.rawValue)")
            return
        }

        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                log.error("Failed to add keychain item", error: KeychainStoreError.unexpectedStatus(addStatus))
                throw KeychainStoreError.unexpectedStatus(addStatus)
            }
            log.info("Saved keychain item for \(key.rawValue)")
            return
        }

        log.error("Failed to update keychain item", error: KeychainStoreError.unexpectedStatus(status))
        throw KeychainStoreError.unexpectedStatus(status)
    }

    func load(_ key: KeychainKey) async throws -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw KeychainStoreError.dataConversionFailed
        }
        return value
    }

    func delete(_ key: KeychainKey) async throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
            log.info("Deleted keychain item for \(key.rawValue)")
            return
        }
        throw KeychainStoreError.unexpectedStatus(status)
    }

    func hasValue(for key: KeychainKey) async -> Bool {
        (try? await load(key))?.isEmpty == false
    }

    private func baseQuery(for key: KeychainKey) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
    }
}
