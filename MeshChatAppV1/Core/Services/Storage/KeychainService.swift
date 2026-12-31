import Foundation
import LocalAuthentication
import Security

/// Secrets live only in the iOS Keychain, protected by Face ID / Touch ID / passcode,
/// and never leave this phone (not included in iCloud or restored to another device).
enum KeychainService {
    private static let service = "lk.meshtalk.secrets"

    enum KeychainError: LocalizedError {
        case status(OSStatus)
        var errorDescription: String? {
            switch self {
            case .status(let code): return "Keychain error \(code). Is a passcode set on this iPhone?"
            }
        }
    }

    /// Reads a 32-byte secret, creating it on first use.
    static func loadOrCreate(account: String, context: LAContext) throws -> Data {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: context,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data { return data }
        // Only create when truly missing. Any other error must not replace the user's identity.
        guard status == errSecItemNotFound else { throw KeychainError.status(status) }

        var bytes = [UInt8](repeating: 0, count: 32)
        let random = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard random == errSecSuccess else { throw KeychainError.status(random) }

        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, &error)
        else { throw KeychainError.status(errSecParam) }

        query.removeValue(forKey: kSecReturnData as String)
        query[kSecValueData as String] = Data(bytes)
        query[kSecAttrAccessControl as String] = access
        let added = SecItemAdd(query as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError.status(added) }
        return Data(bytes)
    }

    static func wipe() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service] as CFDictionary)
    }
}
