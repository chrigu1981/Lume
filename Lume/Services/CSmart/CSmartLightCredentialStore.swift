import Foundation
import Security

nonisolated struct CSmartLightCredentialStore {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.steck.lume.csmart-light-sync",
         kSecAttrAccount as String: "connection",
         kSecAttrSynchronizable as String: false]
    }

    func load() -> CSmartLightConnection? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(CSmartLightConnection.self, from: data)
    }

    func save(_ connection: CSmartLightConnection) throws {
        let attributes: [String: Any] = try [
            kSecValueData as String: JSONEncoder().encode(connection),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CSmartLightError.saveFailed }
    }

    func forget() {
        SecItemDelete(query as CFDictionary)
    }
}
