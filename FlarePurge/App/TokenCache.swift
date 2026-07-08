import Foundation

actor TokenCache {
    private var storage: [String: String] = [:]

    func get(accountID: String) -> String? {
        storage[accountID]
    }

    func set(accountID: String, token: String) {
        storage[accountID] = token
    }

    func invalidate(accountID: String) {
        storage.removeValue(forKey: accountID)
    }

    func invalidateAll() {
        storage.removeAll()
    }
}
