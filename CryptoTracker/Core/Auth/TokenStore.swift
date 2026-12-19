//
//  TokenStore.swift
//  CryptoTracker
//
//  Phase 7A: where the sign-in tokens are kept.
//

import Foundation
import Security

nonisolated struct AuthTokens: Codable, Equatable, Sendable {
    /// Short-lived (60 min), sent as `Authorization: Bearer …`.
    let accessToken: String
    /// Long-lived (30 days), used ONLY to get new tokens. It ROTATES: every refresh returns a new one and the
    /// old one stops working (reusing it ends the whole login, which is why refreshes must never race).
    let refreshToken: String
}

/// Tokens are secrets: the Keychain, never UserDefaults (a backup or a jailbroken phone reads those).
/// A protocol so tests use memory and never touch the simulator's Keychain.
protocol TokenStore: AnyObject {
    func load() -> AuthTokens?
    func save(_ tokens: AuthTokens)
    func clear()
}

final class KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "auth-tokens"

    init(service: String = "BitFuse.CryptoTracker.auth") {
        self.service = service
    }

    func load() -> AuthTokens? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(AuthTokens.self, from: data)
    }

    func save(_ tokens: AuthTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        // Update if present, otherwise add.
        let status = SecItemUpdate(baseQuery() as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = baseQuery()
            item[kSecValueData as String] = data
            // Readable after the first unlock (a background refresh may need it), never copied to another device.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

final class InMemoryTokenStore: TokenStore {
    private var tokens: AuthTokens?

    init(_ tokens: AuthTokens? = nil) {
        self.tokens = tokens
    }

    func load() -> AuthTokens? { tokens }
    func save(_ tokens: AuthTokens) { self.tokens = tokens }
    func clear() { tokens = nil }
}
