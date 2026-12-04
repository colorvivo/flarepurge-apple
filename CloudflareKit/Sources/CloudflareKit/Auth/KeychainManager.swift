import Foundation
import Security

public protocol KeychainProviding: Sendable {
    func save(token: String, forAccount account: String) throws
    func loadToken(forAccount account: String) throws -> String?
    func delete(account: String) throws
    func deleteAll() throws
    func listAccounts() throws -> [String]
}

public enum KeychainError: Error, Equatable, Sendable {
    case unhandled(OSStatus)
    case encodingFailure
    case itemNotFound
}

public struct KeychainManager: KeychainProviding {
    public struct Options: Sendable {
        public let service: String
        public let accessGroup: String?
        public let synchronizable: Bool
        /// Adds `kSecUseDataProtectionKeychain: true` to every query. On macOS
        /// this selects the iOS-style data protection keychain, where
        /// `kSecAttrAccessible` and access groups are honoured; without it,
        /// macOS uses the legacy file-based login keychain (Apple TN3137).
        /// Other platforms ignore the key. Requires a keychain access group
        /// entitlement on macOS, or every call fails with -34018.
        public let useDataProtectionKeychain: Bool
        /// macOS only: also look in the legacy file-based keychain when an item
        /// is missing from the data protection keychain, and delete from both.
        /// Keeps tokens stored by versions before 1.8 readable until
        /// `migrateLegacyItems()` has moved them. Writes never go to the legacy
        /// keychain.
        public let legacyFallback: Bool

        public init(
            service: String,
            accessGroup: String? = nil,
            synchronizable: Bool = false,
            useDataProtectionKeychain: Bool = true,
            legacyFallback: Bool = false
        ) {
            self.service = service
            self.accessGroup = accessGroup
            self.synchronizable = synchronizable
            self.useDataProtectionKeychain = useDataProtectionKeychain
            self.legacyFallback = legacyFallback
        }
    }

    private let options: Options

    public init(options: Options) {
        self.options = options
    }

    /// The legacy file-based keychain (macOS only, when `legacyFallback` is on).
    private var legacy: KeychainManager? {
        #if os(macOS)
        guard options.legacyFallback, options.useDataProtectionKeychain else { return nil }
        return KeychainManager(options: .init(
            service: options.service,
            accessGroup: nil,
            synchronizable: false,
            useDataProtectionKeychain: false,
            legacyFallback: false
        ))
        #else
        return nil
        #endif
    }

    /// This store without the legacy fallback — the migration target.
    private var primaryOnly: KeychainManager {
        KeychainManager(options: .init(
            service: options.service,
            accessGroup: options.accessGroup,
            synchronizable: options.synchronizable,
            useDataProtectionKeychain: options.useDataProtectionKeychain,
            legacyFallback: false
        ))
    }

    public func save(token: String, forAccount account: String) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainError.encodingFailure
        }

        // Skip writing if the stored token already matches.
        if let existing = try loadPrimaryToken(forAccount: account), existing == token {
            return
        }

        var query = baseQuery(account: account)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            let updateQuery = baseQuery(account: account)
            // Only the data changes; the accessibility class set on add stays.
            let attributes: [String: Any] = [
                kSecValueData as String: data
            ]
            let updateStatus = SecItemUpdate(updateQuery as CFDictionary, attributes as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw KeychainError.unhandled(updateStatus)
            }
        } else if addStatus != errSecSuccess {
            throw KeychainError.unhandled(addStatus)
        }
    }

    public func loadToken(forAccount account: String) throws -> String? {
        if let token = try loadPrimaryToken(forAccount: account) {
            return token
        }
        return try legacy?.loadToken(forAccount: account)
    }

    private func loadPrimaryToken(forAccount account: String) throws -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unhandled(status)
        }

        guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            return nil
        }
        return token
    }

    public func delete(account: String) throws {
        let query = baseQuery(account: account)
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
        try legacy?.delete(account: account)
    }

    public func deleteAll() throws {
        let status = SecItemDelete(serviceQuery() as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
        try legacy?.deleteAll()
    }

    public func listAccounts() throws -> [String] {
        var query = serviceQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        var accounts: [String] = []
        if status == errSecSuccess, let items = result as? [[String: Any]] {
            accounts = items.compactMap { $0[kSecAttrAccount as String] as? String }
        } else if status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
        if let legacyAccounts = try legacy?.listAccounts() {
            for account in legacyAccounts where !accounts.contains(account) {
                accounts.append(account)
            }
        }
        return accounts
    }

    /// Moves tokens from the legacy file-based keychain into the data
    /// protection keychain (macOS, security audit 2026-12, M-02). Idempotent:
    /// safe to call on every launch. A legacy item is deleted only after the
    /// new copy has been written and read back; on any failure it stays where
    /// it is (and `loadToken` keeps finding it through the fallback).
    @discardableResult
    public func migrateLegacyItems() -> KeychainMigrator.Report {
        guard let legacy else { return KeychainMigrator.Report() }
        return KeychainMigrator.migrate(from: legacy, to: primaryOnly)
    }

    /// Matches every item of this service (used by `deleteAll`/`listAccounts`).
    private func serviceQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: options.service
        ]
        if let group = options.accessGroup {
            query[kSecAttrAccessGroup as String] = group
        }
        // Always explicit, also when false: on macOS a query that omits the key
        // can match items in BOTH keychains (observed on macOS 27 with the
        // keychain-access-groups entitlement), so a legacy-only delete without
        // an explicit `false` would also wipe the freshly migrated copy.
        query[kSecUseDataProtectionKeychain as String] =
            options.useDataProtectionKeychain ? kCFBooleanTrue : kCFBooleanFalse
        return query
    }

    private func baseQuery(account: String) -> [String: Any] {
        var query = serviceQuery()
        query[kSecAttrAccount as String] = account
        query[kSecAttrSynchronizable as String] = options.synchronizable ? kCFBooleanTrue : kCFBooleanFalse
        return query
    }
}

/// Copies tokens between two stores, deleting the source copy only once the
/// destination holds the same value. Store-agnostic so the policy is testable
/// without a real keychain.
public enum KeychainMigrator {
    public struct Report: Equatable, Sendable {
        /// Copied to the destination and removed from the source.
        public var migrated = 0
        /// Already in the destination (the destination wins); source copy removed.
        public var alreadyPresent = 0
        /// Left in the source because a step failed.
        public var failed = 0

        public init(migrated: Int = 0, alreadyPresent: Int = 0, failed: Int = 0) {
            self.migrated = migrated
            self.alreadyPresent = alreadyPresent
            self.failed = failed
        }
    }

    public static func migrate(from source: KeychainProviding, to destination: KeychainProviding) -> Report {
        var report = Report()
        guard let accounts = try? source.listAccounts() else {
            report.failed += 1
            return report
        }
        for account in accounts {
            do {
                guard let token = try source.loadToken(forAccount: account) else { continue }
                if try destination.loadToken(forAccount: account) != nil {
                    // A token written by the new version is newer than the legacy one.
                    try source.delete(account: account)
                    report.alreadyPresent += 1
                    continue
                }
                try destination.save(token: token, forAccount: account)
                guard try destination.loadToken(forAccount: account) == token else {
                    report.failed += 1
                    continue
                }
                try source.delete(account: account)
                report.migrated += 1
            } catch {
                report.failed += 1
            }
        }
        return report
    }
}

public final class EphemeralKeychain: KeychainProviding, @unchecked Sendable {
    private var storage: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func save(token: String, forAccount account: String) throws {
        lock.lock(); defer { lock.unlock() }
        storage[account] = token
    }

    public func loadToken(forAccount account: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return storage[account]
    }

    public func delete(account: String) throws {
        lock.lock(); defer { lock.unlock() }
        storage.removeValue(forKey: account)
    }

    public func deleteAll() throws {
        lock.lock(); defer { lock.unlock() }
        storage.removeAll()
    }

    public func listAccounts() throws -> [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(storage.keys)
    }
}
