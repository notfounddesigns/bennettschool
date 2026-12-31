import Foundation
import Security

/// Stores small Codable values in the device Keychain. Used for the signed-in
/// account and the kiosk's unlocking manager, in place of the web app's
/// localStorage.
enum Keychain {
    private static let service = "com.bscdecatur.portal"

    static func save<Value: Encodable>(_ value: Value, for key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        delete(key)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data,
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load<Value: Decodable>(_ type: Value.Type, for key: String) -> Value? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// The session token for the signed-in portal account. The server issues
    /// it at sign-in and requires it for account changes (passwords, PINs,
    /// editing students), so it decides who is asking, not the app.
    static var sessionToken: String? {
        get { load(String.self, for: "session_token") }
        set {
            if let newValue {
                save(newValue, for: "session_token")
            } else {
                delete("session_token")
            }
        }
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
