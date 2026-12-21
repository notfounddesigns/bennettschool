import Foundation
import LocalAuthentication
import Security

/// Sign-in with Face ID or Touch ID. The name and password from a successful
/// password sign-in are kept in the Keychain behind the device's biometrics,
/// so reading them back is what shows the Face ID or Touch ID prompt. They
/// never leave the device and are not included in backups.
enum BiometricLogin {
    struct Credentials: Codable, Equatable {
        let name: String
        let password: String
    }

    enum Kind {
        case faceID, touchID, opticID

        var label: String {
            switch self {
            case .faceID: return "Face ID"
            case .touchID: return "Touch ID"
            case .opticID: return "Optic ID"
            }
        }

        var systemImage: String {
            switch self {
            case .faceID: return "faceid"
            case .touchID: return "touchid"
            case .opticID: return "opticid"
            }
        }
    }

    private static let service = "com.bscdecatur.portal.biometric"
    private static let account = "credentials"
    private static let nameKey = "biometricLoginName"

    /// What this device can do right now, or nil when biometrics are
    /// unavailable or nobody is enrolled.
    static var kind: Kind? {
        #if DEBUG
        if PreviewScreen.current == .loginBiometric { return .faceID }
        #endif
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return nil
        }
    }

    /// Whose sign-in is saved, as they typed it. Kept outside the Keychain so
    /// the sign-in screen can offer the button without prompting.
    static var savedName: String? {
        #if DEBUG
        if PreviewScreen.current == .loginBiometric { return PreviewData.manager.name }
        #endif
        return UserDefaults.standard.string(forKey: nameKey)
    }

    /// The kind to offer on the sign-in screen: set up and still usable.
    static var offeredKind: Kind? {
        savedName == nil ? nil : kind
    }

    static func isEnabled(for name: String) -> Bool {
        guard let savedName else { return false }
        return normalized(savedName) == normalized(name)
    }

    /// Saves the sign-in behind biometrics, replacing any earlier one.
    static func enable(_ credentials: Credentials) throws {
        guard let data = try? JSONEncoder().encode(credentials),
              // Tied to the current enrolment: adding a face or finger
              // invalidates the saved sign-in.
              let access = SecAccessControlCreateWithFlags(
                  nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil
              ) else {
            throw APIError(message: "Could not turn on biometric sign-in.")
        }
        disable()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessControl as String: access,
            kSecValueData as String: data,
        ]
        guard SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess else {
            throw APIError(message: "Could not turn on biometric sign-in.")
        }
        UserDefaults.standard.set(credentials.name, forKey: nameKey)
    }

    static func disable() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }

    /// Shows the biometric prompt and returns the saved sign-in. Returns nil
    /// when the person cancels.
    static func credentials(reason: String) async throws -> Credentials? {
        let service = Self.service
        let account = Self.account
        // The Keychain call blocks while the prompt is up.
        let (status, data): (OSStatus, Data?) = await Task.detached {
            let context = LAContext()
            context.localizedReason = reason
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecUseAuthenticationContext as String: context,
            ]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }.value

        switch status {
        case errSecSuccess:
            guard let data, let saved = try? JSONDecoder().decode(Credentials.self, from: data) else {
                disable()
                throw APIError(message: "The saved sign-in could not be read. Sign in with your password.")
            }
            return saved
        case errSecUserCanceled:
            return nil
        case errSecItemNotFound:
            // The item is gone, which is what happens when the enrolled
            // faces or fingerprints change.
            disable()
            throw APIError(message: "Biometric sign-in was turned off because the Face ID or Touch ID settings on this device changed. Sign in with your password to turn it on again.")
        default:
            throw APIError(message: "Could not verify your identity. Sign in with your password.")
        }
    }

    private static func normalized(_ name: String) -> String {
        name.lowercased().split(separator: " ").joined(separator: " ")
    }
}
