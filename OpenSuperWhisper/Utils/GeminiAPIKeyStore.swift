import Foundation
import Security

/// Keeps the Gemini API key in the login Keychain. When nothing is stored, the
/// GEMINI_API_KEY environment variable is used, which is only visible when the
/// app is started from a terminal.
enum GeminiAPIKeyStore {
    static let environmentVariable = "GEMINI_API_KEY"
    private static let account = "gemini-api-key"
    private static var service: String { Bundle.main.bundleIdentifier ?? "OpenSuperWhisper" }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    static func load() -> String? {
        storedKey() ?? environmentKey()
    }

    static func environmentKey(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        normalized(environment[environmentVariable])
    }

    /// Checks for the item without reading the secret, so it never triggers a
    /// Keychain access prompt.
    static func hasStoredKey() -> Bool {
        SecItemCopyMatching(baseQuery as CFDictionary, nil) == errSecSuccess
    }

    static func save(_ key: String) throws {
        guard let key = normalized(key) else { return }
        let value = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(baseQuery as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(baseQuery.merging(value) { $1 } as CFDictionary, nil)
        }
        try check(status)
    }

    static func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func storedKey() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return normalized(String(data: data, encoding: .utf8))
    }

    private static func normalized(_ key: String?) -> String? {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return key
    }

    private static func check(_ status: OSStatus) throws {
        guard status != errSecSuccess else { return }
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                      userInfo: [NSLocalizedDescriptionKey: message])
    }
}
