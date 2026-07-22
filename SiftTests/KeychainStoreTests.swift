import Testing
@testable import Sift

actor InMemoryKeychain: KeychainStoreProtocol {
    private var storage: [KeychainKey: String] = [:]

    func save(_ value: String, for key: KeychainKey) async throws {
        storage[key] = value
    }

    func load(_ key: KeychainKey) async throws -> String? {
        storage[key]
    }

    func delete(_ key: KeychainKey) async throws {
        storage[key] = nil
    }

    func hasValue(for key: KeychainKey) async -> Bool {
        storage[key] != nil
    }
}

struct KeychainStoreTests {
    @Test func saveLoadDelete() async throws {
        let store = InMemoryKeychain()
        try await store.save("sk-test", for: .openaiAPIKey)
        #expect(try await store.load(.openaiAPIKey) == "sk-test")
        #expect(await store.hasValue(for: .openaiAPIKey))
        try await store.delete(.openaiAPIKey)
        #expect(try await store.load(.openaiAPIKey) == nil)
    }
}
