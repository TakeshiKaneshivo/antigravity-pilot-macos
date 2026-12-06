import Foundation
import Security

enum ProxyCredentialStoreError: LocalizedError, Equatable {
    case emptyProfileId
    case encodingFailed
    case keychainError(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyProfileId:
            return "Profile ID cannot be empty."
        case .encodingFailed:
            return "Failed to UTF-8 encode proxy password."
        case .keychainError(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "Keychain error (\(status)): \(message)"
            }
            return "Keychain error (\(status))."
        }
    }
}

enum ProxyCredentialStore {
    static let service = "com.takeshikaneshivo.antigravity-pilot.proxy-auth"

    static func savePassword(_ password: String, forProfileId profileId: String) throws {
        let trimmedProfileId = profileId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProfileId.isEmpty else {
            throw ProxyCredentialStoreError.emptyProfileId
        }

        if password.isEmpty {
            deletePassword(forProfileId: trimmedProfileId)
            return
        }

        guard let passwordData = password.data(using: .utf8) else {
            throw ProxyCredentialStoreError.encodingFailed
        }

        let query = baseQuery(forProfileId: trimmedProfileId)
        let updateAttributes: [String: Any] = [
            kSecValueData as String: passwordData,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = passwordData
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw ProxyCredentialStoreError.keychainError(addStatus)
            }
            return
        }

        throw ProxyCredentialStoreError.keychainError(updateStatus)
    }

    static func loadPassword(forProfileId profileId: String) -> String? {
        let trimmedProfileId = profileId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProfileId.isEmpty else {
            return nil
        }

        var query = baseQuery(forProfileId: trimmedProfileId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let password = String(data: data, encoding: .utf8) else {
            return nil
        }
        return password
    }

    static func deletePassword(forProfileId profileId: String) {
        let trimmedProfileId = profileId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProfileId.isEmpty else {
            return
        }

        let query = baseQuery(forProfileId: trimmedProfileId)
        _ = SecItemDelete(query as CFDictionary)
    }

    private static func baseQuery(forProfileId profileId: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileId,
        ]
    }
}
