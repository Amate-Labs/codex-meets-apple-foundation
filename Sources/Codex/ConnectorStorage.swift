import Foundation
import Security

public enum ConnectorSharedConfiguration {
    public static let appGroupIdentifier = "group.xyz.amatelabs.codexconnector"
    public static let keychainService = "xyz.amatelabs.codexconnector.codex-server"
    public static let keychainAccount = "bearer-token"
    public static let serverURLDefaultsKey = "codexConnector.serverURL"
    public static let pendingOperationsDefaultsKey = "codexConnector.pendingOperations"
    public static let keychainAccessGroupInfoPlistKey = "CodexKeychainAccessGroup"
    public static let keychainAccessGroupSuffix = "xyz.amatelabs.codexconnector.shared"

    public static func defaultKeychainAccessGroup(
        bundle: Bundle = .main
    ) -> String? {
        guard let raw = bundle.object(forInfoDictionaryKey: keychainAccessGroupInfoPlistKey) as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("$("), !trimmed.contains("${") else {
            return nil
        }
        return trimmed
    }
}

public final class SharedConfigurationStore: @unchecked Sendable {
    private let suiteName: String
    private let defaults: UserDefaults

    public init(suiteName: String = ConnectorSharedConfiguration.appGroupIdentifier) {
        self.suiteName = suiteName
        self.defaults = UserDefaults(suiteName: suiteName) ?? .standard
    }

    public func loadServerURLString() -> String? {
        defaults.string(forKey: ConnectorSharedConfiguration.serverURLDefaultsKey)
    }

    public func saveServerURLString(_ value: String?) {
        if let value {
            defaults.set(value, forKey: ConnectorSharedConfiguration.serverURLDefaultsKey)
        } else {
            defaults.removeObject(forKey: ConnectorSharedConfiguration.serverURLDefaultsKey)
        }
    }

    public func makePendingOperationStore() -> UserDefaultsPendingOperationStore {
        UserDefaultsPendingOperationStore(
            suiteName: suiteName,
            storageKey: ConnectorSharedConfiguration.pendingOperationsDefaultsKey
        )
    }
}

public enum KeychainStoreError: Error, Equatable, Sendable, LocalizedError {
    case unexpectedStatus(OSStatus)
    case invalidTokenData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "Keychain error: \(message)"
            }
            return "Keychain error \(status)."
        case .invalidTokenData:
            return "The stored credential is not valid UTF-8 text."
        }
    }
}

public struct KeychainCredentialStore: Sendable {
    public let service: String
    public let account: String
    public let accessGroup: String?

    public init(
        service: String = ConnectorSharedConfiguration.keychainService,
        account: String = ConnectorSharedConfiguration.keychainAccount,
        accessGroup: String? = ConnectorSharedConfiguration.defaultKeychainAccessGroup()
    ) {
        self.service = service
        self.account = account
        self.accessGroup = accessGroup
    }

    public func saveToken(_ token: String) throws {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw KeychainStoreError.invalidTokenData
        }

        let deleteStatus = try withAccessGroupFallback { group in
            SecItemDelete(scopedQuery(accessGroup: group) as CFDictionary)
        }
        guard deleteStatus == errSecSuccess || deleteStatus == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(deleteStatus)
        }

        let addStatus = try withAccessGroupFallback { group in
            var query = baseQuery(accessGroup: group)
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            query[kSecAttrLabel as String] = "Codex Connector App Server Token"
            return SecItemAdd(query as CFDictionary, nil)
        }
        guard addStatus == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(addStatus)
        }
    }

    public func loadToken() throws -> String? {
        var item: CFTypeRef?
        let status = try withAccessGroupFallback { group in
            var query = baseQuery(accessGroup: group)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            item = nil
            return SecItemCopyMatching(query as CFDictionary, &item)
        }

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
        guard let data = item as? Data else {
            throw KeychainStoreError.invalidTokenData
        }
        guard let token = String(data: data, encoding: .utf8) else {
            throw KeychainStoreError.invalidTokenData
        }
        return token
    }

    public func deleteToken() throws {
        let status = try withAccessGroupFallback { group in
            SecItemDelete(baseQuery(accessGroup: group) as CFDictionary)
        }
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }

    private func baseQuery(accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func scopedQuery(accessGroup: String?) -> [String: Any] {
        baseQuery(accessGroup: accessGroup)
    }

    private func withAccessGroupFallback(
        _ operation: (String?) -> OSStatus
    ) throws -> OSStatus {
        if let accessGroup {
            let status = operation(accessGroup)
            if status != errSecMissingEntitlement {
                return status
            }
        }
        return operation(nil)
    }
}
