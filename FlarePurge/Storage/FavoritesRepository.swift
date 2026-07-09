import Foundation
import CloudflareKit
#if canImport(CloudKit)
import CloudKit
#endif

/// Abstracts the CloudKit backend so tests can inject an in-memory double
/// and so the repository compiles on platforms without CloudKit.
protocol CloudKitDatabaseProviding: Sendable {
    func fetchFavoriteZoneIDs() async throws -> [String]
    func addFavorite(zoneID: String) async throws
    func removeFavorite(zoneID: String) async throws
}

/// Owns the canonical "favorite zones" set. The UI reads from `currentIDs()`
/// for immediate UI reactivity; mutations go through `setFavorite` which
/// writes UserDefaults synchronously (so a follow-up `currentIDs()` sees the
/// change) and sends the change to CloudKit best-effort.
///
/// Conflict semantics: `reconcile()` is union-based — offline removes do not
/// propagate back to other devices until the removing device comes online and
/// the delete reaches CloudKit. This is acceptable for v1.0; a
/// last-modified-wins design is tracked for v1.1.
final class FavoritesRepository: @unchecked Sendable {
    private let local: UserDefaults
    private let cloudFactory: (@Sendable () -> CloudKitDatabaseProviding?)?
    private let cloudLock = NSLock()
    /// Serialises the local read-modify-write of the favorites set so that two
    /// concurrent `setFavorite`/`reconcile` calls cannot interleave and drop an
    /// update (last-writer-wins on a stale snapshot). Never held across `await`.
    private let defaultsLock = NSLock()
    private var _cloud: CloudKitDatabaseProviding?
    private let key = "flarepurge.favoriteZoneIDs.v1"

    /// Resolves (and caches) the CloudKit backend lazily. We defer the
    /// `CKContainer` construction until the first favorites interaction so
    /// `AppState.init` never touches iCloud plumbing — which matters on macOS
    /// sandbox launches where eager CloudKit access in release builds can
    /// surface TCC prompts before the main window is even on screen.
    private var cloud: CloudKitDatabaseProviding? {
        cloudLock.lock(); defer { cloudLock.unlock() }
        if let cached = _cloud { return cached }
        guard let cloudFactory else { return nil }
        let resolved = cloudFactory()
        _cloud = resolved
        return resolved
    }

    init(local: UserDefaults, cloud: CloudKitDatabaseProviding? = nil) {
        self.local = local
        self._cloud = cloud
        self.cloudFactory = nil
    }

    init(local: UserDefaults, cloudFactory: @escaping @Sendable () -> CloudKitDatabaseProviding?) {
        self.local = local
        self._cloud = nil
        self.cloudFactory = cloudFactory
    }

    func currentIDs() -> Set<String> {
        defaultsLock.lock(); defer { defaultsLock.unlock() }
        return unlockedIDs()
    }

    private func unlockedIDs() -> Set<String> {
        Set((local.array(forKey: key) as? [String]) ?? [])
    }

    /// Atomically reads, transforms and writes the favorites set under
    /// `defaultsLock` so concurrent callers can't clobber each other's writes.
    private func mutateLocal(_ transform: (inout Set<String>) -> Void) {
        defaultsLock.lock(); defer { defaultsLock.unlock() }
        var ids = unlockedIDs()
        transform(&ids)
        local.set(Array(ids), forKey: key)
    }

    /// Sets the favorite status for `zoneID`. Writes UserDefaults first (so
    /// the UI observes the change instantly when it re-reads `currentIDs`)
    /// then pushes the change to CloudKit. Cloud failures are logged and
    /// swallowed — the local source of truth stays consistent.
    func setFavorite(zoneID: String, isFavorite: Bool) async {
        mutateLocal { ids in
            if isFavorite {
                ids.insert(zoneID)
            } else {
                ids.remove(zoneID)
            }
        }

        guard let cloud else { return }
        do {
            if isFavorite {
                try await cloud.addFavorite(zoneID: zoneID)
            } else {
                try await cloud.removeFavorite(zoneID: zoneID)
            }
        } catch {
            ErrorDisplay.log(error, operation: "favorites.sync")
        }
    }

    /// Union-merges local + remote IDs and writes the result back to
    /// UserDefaults. Safe to call on every zones-load; if CloudKit is
    /// unreachable, local state is preserved.
    func reconcile() async {
        guard let cloud else { return }
        do {
            let remote = Set(try await cloud.fetchFavoriteZoneIDs())
            mutateLocal { $0.formUnion(remote) }
        } catch {
            ErrorDisplay.log(error, operation: "favorites.reconcile")
        }
    }
}

#if canImport(CloudKit)
final class CloudKitFavoritesDatabase: CloudKitDatabaseProviding {
    private let container: CKContainer
    private let database: CKDatabase
    private let recordType = "FavoriteZone"

    init(container: CKContainer = CKContainer(identifier: "iCloud.com.colorvivo.flarepurge")) {
        self.container = container
        self.database = container.privateCloudDatabase
    }

    func fetchFavoriteZoneIDs() async throws -> [String] {
        var ids: [String] = []
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        var response = try await database.records(matching: query)
        while true {
            for (_, result) in response.matchResults {
                if case .success(let record) = result, let zoneID = record["zoneID"] as? String {
                    ids.append(zoneID)
                }
            }
            // Follow the cursor: `records(matching:)` returns at most one page
            // (CKQueryOperation.maximumResults). Without this a user with more
            // favorites than the page size would only ever sync the first page.
            guard let cursor = response.queryCursor else { break }
            response = try await database.records(continuingMatchFrom: cursor)
        }
        return ids
    }

    func addFavorite(zoneID: String) async throws {
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: zoneID))
        record["zoneID"] = zoneID as CKRecordValue
        record["pinnedAt"] = Date() as CKRecordValue
        do {
            _ = try await database.save(record)
        } catch let error as CKError where error.code == .serverRecordChanged {
            // Record already present with a different change tag. The
            // favorite is effectively "still on" remotely, which is our goal.
        }
    }

    func removeFavorite(zoneID: String) async throws {
        do {
            _ = try await database.deleteRecord(withID: CKRecord.ID(recordName: zoneID))
        } catch let error as CKError where error.code == .unknownItem {
            // Already absent remotely. Goal state reached.
        }
    }
}
#endif
