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

        public init(service: String, accessGroup: String? = nil, synchronizable: Bool = false) {
            self.service = service
            self.accessGroup = accessGroup
            self.synchronizable = synchronizable
        }
    }

    private let options: Options

    public init(options: Options) {
        self.options = options
    }

    public func save(token: String, forAccount account: String) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainError.encodingFailure
        }

        // Skip writing if the stored token already matches — avoids triggering the
        // macOS Keychain access dialog on every launch when nothing has changed.
        if let existing = try loadToken(forAccount: account), existing == token {
            return
        }

        var query = baseQuery(account: account)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecDuplicateItem {
            let updateQuery = baseQuery(account: account)
            // IMPORTANT: do not include kSecAttrAccessible here. Changing the ACL on
            // each update re-prompts the user for keychain confirmation every time.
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
    }

    public func deleteAll() throws {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: options.service
        ]
        if let group = options.accessGroup {
            query[kSecAttrAccessGroup as String] = group
        }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.unhandled(status)
        }
    }

    public func listAccounts() throws -> [String] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: options.service,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true
        ]
        if let group = options.accessGroup {
            query[kSecAttrAccessGroup as String] = group
        }

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw KeychainError.unhandled(status) }

        guard let items = result as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: options.service,
            kSecAttrAccount as String: account
        ]
        if let group = options.accessGroup {
            query[kSecAttrAccessGroup as String] = group
        }
        query[kSecAttrSynchronizable as String] = options.synchronizable ? kCFBooleanTrue : kCFBooleanFalse
        return query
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
