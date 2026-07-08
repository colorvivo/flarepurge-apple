import Foundation

public struct StoredAccount: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let cloudflareAccountID: String?
    public let label: String
    public let tokenKeychainAccount: String
    public let addedAt: Date

    public init(
        id: String,
        cloudflareAccountID: String? = nil,
        label: String,
        tokenKeychainAccount: String,
        addedAt: Date = .now
    ) {
        self.id = id
        self.cloudflareAccountID = cloudflareAccountID
        self.label = label
        self.tokenKeychainAccount = tokenKeychainAccount
        self.addedAt = addedAt
    }
}

public protocol AccountStoring: Sendable {
    func loadAccounts() throws -> [StoredAccount]
    func saveAccounts(_ accounts: [StoredAccount]) throws
    func activeAccountID() -> String?
    func setActiveAccountID(_ id: String?)
}

public final class UserDefaultsAccountStore: AccountStoring, @unchecked Sendable {
    private enum Keys {
        static let accounts = "cloudflarekit.accounts.v1"
        static let activeAccountID = "cloudflarekit.activeAccountID.v1"
    }

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public func loadAccounts() throws -> [StoredAccount] {
        lock.lock(); defer { lock.unlock() }
        guard let data = defaults.data(forKey: Keys.accounts) else { return [] }
        return try JSONDecoder().decode([StoredAccount].self, from: data)
    }

    public func saveAccounts(_ accounts: [StoredAccount]) throws {
        lock.lock(); defer { lock.unlock() }
        let data = try JSONEncoder().encode(accounts)
        defaults.set(data, forKey: Keys.accounts)
    }

    public func activeAccountID() -> String? {
        defaults.string(forKey: Keys.activeAccountID)
    }

    public func setActiveAccountID(_ id: String?) {
        defaults.set(id, forKey: Keys.activeAccountID)
    }
}
