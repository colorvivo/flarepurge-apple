import Foundation
@testable import FlarePurge

/// Thread-safe in-memory stand-in for the CloudKit private database.
///
/// Models the two consistency levels of the real thing: `records` is the
/// authoritative store (what a by-ID fetch sees), while `queryOverride`, when
/// set, is what the eventually consistent query returns instead, so tests can
/// simulate an index that lags behind recent saves and deletes.
actor MockCloudKitDatabase: CloudKitDatabaseProviding {
    private(set) var records: [String: Date] = [:]
    var queryOverride: [String]?
    var account = "icloud-user-A"
    private(set) var fetchCalls = 0
    private(set) var lookupCalls: [[String]] = []
    private(set) var operations: [String] = []
    var fetchError: Error?
    var accountError: Error?
    var addError: Error?
    var removeError: Error?
    /// When set, add/remove wait until `resume()` is called.
    private var paused = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(initial: Set<String> = []) {
        for id in initial { records[id] = Date(timeIntervalSince1970: 0) }
    }

    // MARK: Test controls

    func seed(_ ids: [String: Date]) { records = ids }
    func seedFavorites(_ ids: Set<String>) {
        records = Dictionary(uniqueKeysWithValues: ids.map { ($0, Date(timeIntervalSince1970: 0)) })
    }
    func setQueryOverride(_ ids: [String]?) { queryOverride = ids }
    func setAccount(_ id: String) { account = id }
    func setFetchError(_ error: Error?) { fetchError = error }
    func setAccountError(_ error: Error?) { accountError = error }
    func setAddError(_ error: Error?) { addError = error }
    func setRemoveError(_ error: Error?) { removeError = error }
    func pause() { paused = true }
    func resume() {
        paused = false
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }
    var ids: Set<String> { Set(records.keys) }

    // MARK: CloudKitDatabaseProviding

    func accountIdentifier() async throws -> String {
        if let accountError { throw accountError }
        return account
    }

    func fetchFavorites() async throws -> [RemoteFavorite] {
        fetchCalls += 1
        if let fetchError { throw fetchError }
        if let queryOverride {
            return queryOverride.map { RemoteFavorite(zoneID: $0, pinnedAt: records[$0]) }
        }
        return records.map { RemoteFavorite(zoneID: $0.key, pinnedAt: $0.value) }
    }

    func existingFavoriteIDs(among zoneIDs: [String]) async throws -> Set<String> {
        lookupCalls.append(zoneIDs)
        if let fetchError { throw fetchError }
        return Set(zoneIDs.filter { records[$0] != nil })
    }

    func addFavorite(zoneID: String) async throws {
        await waitIfPaused()
        operations.append("+\(zoneID)")
        if let addError { throw addError }
        if records[zoneID] == nil { records[zoneID] = Date() }
    }

    func removeFavorite(zoneID: String) async throws {
        await waitIfPaused()
        operations.append("-\(zoneID)")
        if let removeError { throw removeError }
        records[zoneID] = nil
    }

    private func waitIfPaused() async {
        guard paused else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}
