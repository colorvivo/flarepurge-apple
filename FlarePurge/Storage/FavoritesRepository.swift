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
        Set((local.array(forKey: key) as? [String]) ?? [])
    }

    /// Sets the favorite status for `zoneID`. Writes UserDefaults first (so
    /// the UI observes the change instantly when it re-reads `currentIDs`)
    /// then pushes the change to CloudKit. Cloud failures are logged and
    /// swallowed — the local source of truth stays consistent.
    func setFavorite(zoneID: String, isFavorite: Bool) async {
        var ids = currentIDs()
        if isFavorite {
            ids.insert(zoneID)
        } else {
            ids.remove(zoneID)
        }
        local.set(Array(ids), forKey: key)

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
            let merged = remote.union(currentIDs())
            local.set(Array(merged), forKey: key)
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
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        let (matchResults, _) = try await database.records(matching: query)
        return matchResults.compactMap { _, result in
            if case .success(let record) = result {
                return record["zoneID"] as? String
            }
            return nil
        }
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
