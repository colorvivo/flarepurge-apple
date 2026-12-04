import Foundation
import Observation
import CloudflareKit
#if canImport(CloudKit)
import CloudKit
#endif

/// One `FavoriteZone` record as read from CloudKit.
struct RemoteFavorite: Equatable, Sendable {
    let zoneID: String
    let pinnedAt: Date?
}

/// Abstracts the CloudKit backend so tests can inject an in-memory double
/// and so the repository compiles on platforms without CloudKit.
///
/// Schema (unchanged since 1.0, so 1.7.3 keeps syncing with newer builds):
/// record type `FavoriteZone` in the default zone of the private database,
/// record name = zone ID, fields `zoneID` (String) and `pinnedAt` (Date).
protocol CloudKitDatabaseProviding: Sendable {
    /// Opaque, stable identifier of the signed-in iCloud user. Throws when
    /// there is no usable iCloud account.
    func accountIdentifier() async throws -> String
    /// Every favorite record, following the query cursor. Backed by a query,
    /// so it is eventually consistent: a record saved or deleted seconds ago
    /// may be missing or still present.
    func fetchFavorites() async throws -> [RemoteFavorite]
    /// Strongly consistent lookup by record ID: the subset of `zoneIDs` that
    /// exist remotely right now.
    func existingFavoriteIDs(among zoneIDs: [String]) async throws -> Set<String>
    /// Idempotent: succeeds when the record already exists.
    func addFavorite(zoneID: String) async throws
    /// Idempotent: succeeds when the record is already gone.
    func removeFavorite(zoneID: String) async throws
}

/// The single source of truth for favorite zones, shared by every screen
/// (zone list, Mac table, zone detail, bulk-purge menus) through `AppState`.
///
/// - **Local first.** Changes apply synchronously to `orderedIDs` (observable,
///   so every view updates at once) and persist to the App Group defaults.
/// - **Outbox.** Each change is recorded as the desired state per zone in a
///   persisted outbox and pushed to CloudKit by a serial pipeline. Failed
///   pushes (offline, no iCloud, quota) stay queued and are retried on the
///   next sync instead of being dropped.
/// - **Three-way merge.** A sync compares the remote set with the local set
///   and with the remote set seen at the previous sync (the baseline), so a
///   favorite removed on another device is removed here too, and one removed
///   here is not resurrected by a stale remote copy. Before 1.7.4 the merge
///   was a plain union, which brought deleted favorites back.
/// - **Order.** Favorites keep a user-defined order (append on add, explicit
///   moves). The order is local to the device: the 1.7.3 schema has no field
///   for it and production CloudKit schemas only accept new fields after a
///   manual deploy. Favorites that arrive from another device are appended by
///   `pinnedAt`.
@Observable
@MainActor
final class FavoritesRepository {
    static let storageKey = "flarepurge.favoriteZoneIDs.v1"
    static let pendingKey = "flarepurge.favorites.pending.v1"
    static let baselineKey = "flarepurge.favorites.baseline.v1"
    static let baselineAccountKey = "flarepurge.favorites.baselineAccount.v1"
    static let orderInitializedKey = "flarepurge.favorites.orderInitialized.v1"

    /// Favorite zone IDs in display order. Every screen reads this (directly
    /// or through `isFavorite`), so a change is visible everywhere at once.
    private(set) var orderedIDs: [String] = []
    @ObservationIgnored private var idSet: Set<String> = []
    @ObservationIgnored private var position: [String: Int] = [:]

    @ObservationIgnored private let local: UserDefaults
    @ObservationIgnored private let cloudFactory: (@Sendable () -> CloudKitDatabaseProviding?)?
    @ObservationIgnored private var resolvedCloud: CloudKitDatabaseProviding?
    @ObservationIgnored private var cloudResolved = false

    /// Desired remote state per zone ID, not yet confirmed by CloudKit.
    @ObservationIgnored private(set) var pending: [String: Bool] = [:]
    /// Remote IDs seen at the last successful sync, for the three-way merge.
    /// `nil` until the first sync with the current iCloud account.
    @ObservationIgnored private(set) var baseline: Set<String>?
    @ObservationIgnored private var baselineAccount: String?

    /// Tail of the serial CloudKit pipeline. Pushes and syncs never overlap,
    /// so a fetch can't race a push and two pushes can't reorder.
    @ObservationIgnored private var pipelineTail: Task<Void, Never>?
    @ObservationIgnored private var queuedSync: Task<Void, Never>?
    @ObservationIgnored private var accountObserver: NSObjectProtocol?

    /// Local-only repository with an optional CloudKit backend built eagerly
    /// (tests and demo).
    init(local: UserDefaults, cloud: CloudKitDatabaseProviding? = nil) {
        self.local = local
        self.cloudFactory = nil
        self.resolvedCloud = cloud
        self.cloudResolved = true
        loadState()
    }

    /// Repository whose CloudKit backend is built lazily on the first sync,
    /// so `AppState.init` never touches iCloud plumbing (on a sandboxed Mac,
    /// eager CloudKit access can raise prompts before the window is up).
    init(local: UserDefaults, cloudFactory: @escaping @Sendable () -> CloudKitDatabaseProviding?) {
        self.local = local
        self.cloudFactory = cloudFactory
        loadState()
        #if canImport(CloudKit)
        // A different iCloud user (or signing back in) must re-sync, and the
        // baseline of the previous user must not be used to delete anything.
        accountObserver = NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
        #endif
    }

    private var cloud: CloudKitDatabaseProviding? {
        if !cloudResolved {
            cloudResolved = true
            resolvedCloud = cloudFactory?()
        }
        return resolvedCloud
    }

    private var hasCloud: Bool { cloudFactory != nil || resolvedCloud != nil }

    // MARK: - Reads

    func isFavorite(_ zoneID: String) -> Bool {
        // Read the observable array so a view that only asks `isFavorite`
        // still re-renders when favorites change.
        _ = orderedIDs.count
        return idSet.contains(zoneID)
    }

    func currentIDs() -> Set<String> {
        _ = orderedIDs.count
        return idSet
    }

    /// Display index of a favorite, for sorting. `nil` when not a favorite.
    func orderIndex(of zoneID: String) -> Int? {
        _ = orderedIDs.count
        return position[zoneID]
    }

    // MARK: - Local mutations

    /// Marks or unmarks a favorite. Applies locally at once and queues the
    /// CloudKit push. `index` re-inserts at a given position (used by undo).
    func setFavorite(zoneID: String, isFavorite: Bool, at index: Int? = nil) {
        guard idSet.contains(zoneID) != isFavorite else { return }
        var order = orderedIDs
        if isFavorite {
            let target = min(max(index ?? order.count, 0), order.count)
            order.insert(zoneID, at: target)
        } else {
            order.removeAll { $0 == zoneID }
        }
        apply(order)
        enqueueRemote(zoneID: zoneID, isFavorite: isFavorite)
    }

    /// Flips the favorite state and returns the new one.
    @discardableResult
    func toggle(zoneID: String) -> Bool {
        let newValue = !idSet.contains(zoneID)
        setFavorite(zoneID: zoneID, isFavorite: newValue)
        return newValue
    }

    /// Moves a favorite `offset` places (negative = up) among `visibleIDs`,
    /// the favorites the screen shows in order. Favorites of zones the active
    /// account can't see keep their slots. Returns `false` when it can't move.
    @discardableResult
    func move(zoneID: String, by offset: Int, among visibleIDs: [String]) -> Bool {
        let visible = visibleIDs.filter { idSet.contains($0) }
        guard let from = visible.firstIndex(of: zoneID) else { return false }
        let to = from + offset
        guard to >= 0, to < visible.count, to != from else { return false }
        var reordered = visible
        reordered.remove(at: from)
        reordered.insert(zoneID, at: to)
        // Write the reordered visible IDs back into the slots they occupied.
        let slots = visible.compactMap { position[$0] }.sorted()
        var order = orderedIDs
        for (slot, id) in zip(slots, reordered) {
            order[slot] = id
        }
        apply(order)
        local.set(true, forKey: Self.orderInitializedKey)
        return true
    }

    /// One-time migration for favorites saved before 1.7.4, which were stored
    /// as an unordered set: sort the ones we can name alphabetically (the
    /// order the list showed until now). New installs skip it.
    func adoptInitialOrderIfNeeded(names: [String: String]) {
        guard !local.bool(forKey: Self.orderInitializedKey), !names.isEmpty else { return }
        let known = orderedIDs.filter { names[$0] != nil }
        let unknown = orderedIDs.filter { names[$0] == nil }
        let sorted = known.sorted {
            (names[$0] ?? "").localizedCaseInsensitiveCompare(names[$1] ?? "") == .orderedAscending
        }
        apply(sorted + unknown)
        local.set(true, forKey: Self.orderInitializedKey)
    }

    // MARK: - CloudKit

    /// Pushes queued changes, then fetches the remote set and merges it.
    /// Safe to call often (launch, foreground, zone loads): calls made while
    /// a sync is already waiting in the pipeline share it.
    func sync() async {
        guard hasCloud else { return }
        if let queuedSync {
            await queuedSync.value
            return
        }
        let task = enqueue { [weak self] in
            guard let self else { return }
            self.queuedSync = nil
            await self.pushPending()
            await self.fetchAndMerge()
        }
        queuedSync = task
        await task.value
    }

    /// Waits until every queued CloudKit operation has finished.
    func waitForPendingOperations() async {
        await pipelineTail?.value
    }

    /// Kept for callers written against 1.7.3.
    func reconcile() async {
        await sync()
    }

    private func enqueueRemote(zoneID: String, isFavorite: Bool) {
        guard hasCloud else { return }
        pending[zoneID] = isFavorite
        persistSyncState()
        enqueue { [weak self] in await self?.pushPending() }
    }

    @discardableResult
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = pipelineTail
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        pipelineTail = task
        return task
    }

    /// Sends every queued change in zone-ID order. Stops at the first failure
    /// (usually no network or no iCloud) and keeps the rest queued.
    private func pushPending() async {
        guard let cloud, !pending.isEmpty else { return }
        for (zoneID, wanted) in pending.sorted(by: { $0.key < $1.key }) {
            // The user may have flipped it again while an earlier push ran.
            guard pending[zoneID] == wanted else { continue }
            do {
                if wanted {
                    try await cloud.addFavorite(zoneID: zoneID)
                } else {
                    try await cloud.removeFavorite(zoneID: zoneID)
                }
            } catch {
                ErrorDisplay.log(error, operation: "favorites.sync")
                break
            }
            if pending[zoneID] == wanted {
                pending[zoneID] = nil
            }
            if wanted {
                baseline?.insert(zoneID)
            } else {
                baseline?.remove(zoneID)
            }
            persistSyncState()
        }
    }

    private func fetchAndMerge() async {
        guard let cloud else { return }
        do {
            let account = try await cloud.accountIdentifier()
            let remote = try await cloud.fetchFavorites()
            if account != baselineAccount {
                // First sync, or another iCloud user: no shared history, so
                // fall back to a union (never delete on a first contact).
                baseline = nil
                baselineAccount = account
            }
            var remoteIDs = Set(remote.map(\.zoneID))

            // The query can lag behind recent saves and deletes. Confirm every
            // difference against the baseline with a by-ID fetch, which is
            // strongly consistent, before acting on it.
            if let baseline {
                let suspects = baseline.symmetricDifference(remoteIDs)
                if !suspects.isEmpty {
                    let present = try await cloud.existingFavoriteIDs(among: suspects.sorted())
                    remoteIDs.subtract(suspects.subtracting(present))
                    remoteIDs.formUnion(present)
                }
            }
            merge(remote: remote, remoteIDs: remoteIDs)
        } catch {
            ErrorDisplay.log(error, operation: "favorites.reconcile")
            return
        }
        if !pending.isEmpty {
            await pushPending()
        }
    }

    /// Applies the remote snapshot to the current local state. Runs after the
    /// awaits above, so it sees any change the user made meanwhile; those are
    /// in `pending` and always win.
    private func merge(remote: [RemoteFavorite], remoteIDs: Set<String>) {
        let base = baseline ?? []
        var order = orderedIDs

        // Removed on another device: we had seen it remotely, it's gone now,
        // and nothing local is pending for it.
        let removedRemotely = base.subtracting(remoteIDs).filter { pending[$0] == nil }
        order.removeAll { removedRemotely.contains($0) }

        // Added on another device (or not yet known here).
        let present = Set(order)
        let added = remote
            .filter { remoteIDs.contains($0.zoneID) && !present.contains($0.zoneID) && pending[$0.zoneID] == nil }
            .sorted {
                switch ($0.pinnedAt, $1.pinnedAt) {
                case let (a?, b?) where a != b: return a < b
                case (_?, nil): return true
                case (nil, _?): return false
                default: return $0.zoneID < $1.zoneID
                }
            }
        var seen = present
        for favorite in added where seen.insert(favorite.zoneID).inserted {
            order.append(favorite.zoneID)
        }
        // Remote IDs confirmed by ID but missing from the query results.
        for id in remoteIDs.sorted() where !seen.contains(id) && pending[id] == nil {
            seen.insert(id)
            order.append(id)
        }

        // Local favorites the server has never had (an add that failed in
        // 1.7.3, or one made with another iCloud user): push them.
        for id in order where !remoteIDs.contains(id) && pending[id] == nil {
            pending[id] = true
        }

        apply(order)
        baseline = remoteIDs
        persistSyncState()
    }

    // MARK: - Persistence

    private func apply(_ order: [String]) {
        var unique: [String] = []
        var set: Set<String> = []
        for id in order where set.insert(id).inserted {
            unique.append(id)
        }
        idSet = set
        position = Dictionary(uniqueKeysWithValues: unique.enumerated().map { ($1, $0) })
        if unique != orderedIDs {
            orderedIDs = unique
        }
        local.set(unique, forKey: Self.storageKey)
    }

    private func loadState() {
        let stored = local.stringArray(forKey: Self.storageKey)
        if stored == nil {
            // Nothing from an older version to reorder.
            local.set(true, forKey: Self.orderInitializedKey)
        }
        var unique: [String] = []
        var set: Set<String> = []
        for id in stored ?? [] where set.insert(id).inserted {
            unique.append(id)
        }
        orderedIDs = unique
        idSet = set
        position = Dictionary(uniqueKeysWithValues: unique.enumerated().map { ($1, $0) })
        pending = (local.dictionary(forKey: Self.pendingKey) as? [String: Bool]) ?? [:]
        baseline = local.stringArray(forKey: Self.baselineKey).map(Set.init)
        baselineAccount = local.string(forKey: Self.baselineAccountKey)
    }

    private func persistSyncState() {
        local.set(pending, forKey: Self.pendingKey)
        if let baseline {
            local.set(baseline.sorted(), forKey: Self.baselineKey)
        } else {
            local.removeObject(forKey: Self.baselineKey)
        }
        local.set(baselineAccount, forKey: Self.baselineAccountKey)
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

    func accountIdentifier() async throws -> String {
        try await container.userRecordID().recordName
    }

    func fetchFavorites() async throws -> [RemoteFavorite] {
        var favorites: [RemoteFavorite] = []
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        var response = try await database.records(matching: query)
        while true {
            for (recordID, result) in response.matchResults {
                if case .success(let record) = result {
                    favorites.append(Self.favorite(from: record, id: recordID))
                }
            }
            // Follow the cursor: one call returns at most one page.
            guard let cursor = response.queryCursor else { break }
            response = try await database.records(continuingMatchFrom: cursor)
        }
        return favorites
    }

    func existingFavoriteIDs(among zoneIDs: [String]) async throws -> Set<String> {
        var present: Set<String> = []
        var start = 0
        while start < zoneIDs.count {
            let chunk = Array(zoneIDs[start..<min(start + 200, zoneIDs.count)])
            start += chunk.count
            let ids = chunk.map { CKRecord.ID(recordName: $0) }
            let results = try await database.records(for: ids, desiredKeys: [])
            for (recordID, result) in results {
                switch result {
                case .success:
                    present.insert(recordID.recordName)
                case .failure(let error as CKError) where error.code == .unknownItem:
                    continue
                case .failure(let error):
                    throw error
                }
            }
        }
        return present
    }

    func addFavorite(zoneID: String) async throws {
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: zoneID))
        record["zoneID"] = zoneID as CKRecordValue
        record["pinnedAt"] = Date() as CKRecordValue
        do {
            _ = try await database.save(record)
        } catch let error as CKError where error.code == .serverRecordChanged {
            // Already present remotely: the goal state.
        }
    }

    func removeFavorite(zoneID: String) async throws {
        do {
            _ = try await database.deleteRecord(withID: CKRecord.ID(recordName: zoneID))
        } catch let error as CKError where error.code == .unknownItem {
            // Already absent remotely: the goal state.
        }
    }

    private static func favorite(from record: CKRecord, id: CKRecord.ID) -> RemoteFavorite {
        // Record name and `zoneID` are written together; prefer the field and
        // fall back to the record name.
        let zoneID = (record["zoneID"] as? String) ?? id.recordName
        return RemoteFavorite(zoneID: zoneID, pinnedAt: record["pinnedAt"] as? Date)
    }
}
#endif
