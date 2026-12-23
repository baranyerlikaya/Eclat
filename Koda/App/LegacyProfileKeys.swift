import Foundation
import Security

/// Only remove old credentials when the user explicitly deletes their local profile.
enum LegacyProfileKeys {
    static func delete(_ id: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "ivors.Koda.cloud",
            kSecAttrAccount as String: id.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}
