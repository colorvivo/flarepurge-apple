import Foundation
import Observation
import CloudflareKit

@Observable
@MainActor
final class ZoneListViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded(zones: [Zone])
        case empty
        case error(String)
    }

    struct AccountGroup: Identifiable, Equatable {
        let id: String
        let name: String
        let zones: [Zone]
    }

    var state: State = .idle
    /// `true` when the error shown is Cloudflare rejecting the token itself
    /// (revoked, deleted, expired): the error screen then offers to enter a
    /// new token for this account, since retrying cannot help.
    private(set) var tokenRejected = false
    /// What the user typed. The filter follows it 150 ms later
    /// (`appliedSearch`), so typing doesn't refilter on every key (P-3).
    var searchText: String = "" {
        didSet { scheduleSearch() }
    }
    /// The query the derived lists are filtered with.
    private(set) var appliedSearch: String = ""
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    var expandedAccountIDs: Set<String> = []
    var isRefreshing: Bool = false
    var lastRefreshAt: Date?

    var allZones: [Zone] = [] {
        didSet {
            zonesVersion &+= 1
            appState.rememberZones(allZones)
        }
    }
    @ObservationIgnored private var zonesVersion = 0
    /// True while the painted list comes from the on-disk cache and the
    /// background fetch hasn't landed yet. Surfaced in the header so the
    /// user knows they're looking at a possibly-stale snapshot.
    var isFromCache: Bool = false
    private let appState: AppState
    /// The FlarePurge account whose zones this model lists. `nil` follows
    /// the active account (tests). AppState keeps one model per account, so
    /// switching tabs or accounts keeps the list, search and scroll (P-1).
    let accountID: String?
    private let favoritesRepository: FavoritesRepository
    private let zoneCache: ZoneCaching

    /// "Updated just now" / "Updated 5 min ago" for `lastRefreshAt`, relative
    /// to `now`. Views call it from a `TimelineView` so it ticks by itself.
    /// Anything under a minute (or slightly in the future, clock skew) reads
    /// "just now" instead of "in 0 s" (UX audit 2026-12, U-12).
    func lastRefreshLabel(now: Date = Date()) -> String? {
        guard let when = lastRefreshAt else { return nil }
        return Self.refreshLabel(for: when, now: now)
    }

    nonisolated static func refreshLabel(for when: Date, now: Date) -> String {
        if now.timeIntervalSince(when) < 60 {
            return String(localized: "zoneList.updated.now", defaultValue: "Updated just now")
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let relative = formatter.localizedString(for: when, relativeTo: now)
        return String(localized: "zoneList.updated.relative", defaultValue: "Updated \(relative)")
    }

    /// Zones younger than this are shown without asking Cloudflare again.
    static let freshness: TimeInterval = 5 * 60

    init(appState: AppState, accountID: String? = nil) {
        self.appState = appState
        self.accountID = accountID
        self.favoritesRepository = appState.favoritesRepository
        self.zoneCache = appState.zoneCache
    }

    /// Favorite zone IDs, read from the shared repository so every screen
    /// agrees (before 1.7.4 each view model kept its own copy).
    var favoriteIDs: Set<String> {
        favoritesRepository.currentIDs()
    }

    // MARK: - Derived lists (memoized, P-3)

    /// Every list the screens read, computed once per change of the zones,
    /// the applied search or the favorites order, instead of on every access
    /// (rows used to ask for `favorites.count` and `hasMultipleAccounts`,
    /// each rebuilding the whole list).
    private struct Snapshot {
        struct Key: Equatable {
            let zonesVersion: Int
            let search: String
            let favoriteOrder: [String]
        }
        let key: Key
        let filteredZones: [Zone]
        let favorites: [Zone]
        let allFavorites: [Zone]
        let nonFavoriteGroups: [AccountGroup]
        let hasMultipleAccounts: Bool
        let accountPurgeTargets: [AccountPurgeTarget]
        let urlMatch: URLMatch?
    }

    /// What a URL pasted in the search resolves to (R1): local matching on
    /// the zone names, no request.
    enum URLMatch: Equatable {
        /// The zone in this list (any Cloudflare account of this key).
        case here(Zone)
        /// Not here, but in the cached zones of another saved account.
        case otherAccount(Zone, accountID: String, accountLabel: String)
        /// It is a URL, but no zone of any saved account matches its host.
        case none(host: String)
    }

    /// The zone of the URL in the search, or `nil` for a plain search.
    var urlMatch: URLMatch? { snapshot.urlMatch }

    /// Resolves `search` when it holds a URL or a domain. A plain zone name
    /// ("example.com") stays a normal search; a URL or a subdomain finds the
    /// zone whose name is its host or closest parent domain.
    static func resolveURL(
        search: String,
        zones: [Zone],
        otherAccounts: () -> [(id: String, label: String, zones: [Zone])]
    ) -> URLMatch? {
        guard let host = ZoneLookup.host(in: search) else { return nil }
        let looksLikeURL = search.contains("://") || search.contains("/")
        if let zone = ZoneLookup.bestMatch(forHost: host, in: zones, name: \.name) {
            if !looksLikeURL && ZoneLookup.normalizedDomain(zone.name) == host { return nil }
            return .here(zone)
        }
        for account in otherAccounts() {
            if let zone = ZoneLookup.bestMatch(forHost: host, in: account.zones, name: \.name) {
                return .otherAccount(zone, accountID: account.id, accountLabel: account.label)
            }
        }
        return looksLikeURL ? .none(host: host) : nil
    }

    @ObservationIgnored private var cachedSnapshot: Snapshot?
    @ObservationIgnored private var lowercasedNames: (version: Int, names: [String])?

    private var snapshot: Snapshot {
        // Reading these registers the observation dependencies.
        let key = Snapshot.Key(
            zonesVersion: allZones.isEmpty ? -1 : zonesVersion,
            search: appliedSearch.trimmingCharacters(in: .whitespacesAndNewlines),
            favoriteOrder: favoritesRepository.orderedIDs
        )
        if let cachedSnapshot, cachedSnapshot.key == key { return cachedSnapshot }
        let built = buildSnapshot(key: key)
        cachedSnapshot = built
        return built
    }

    private func buildSnapshot(key: Snapshot.Key) -> Snapshot {
        let zones = allZones
        let filtered: [Zone]
        let urlMatch = key.search.isEmpty ? nil : Self.resolveURL(
            search: key.search, zones: zones, otherAccounts: { self.otherAccountsZones() })
        if key.search.isEmpty {
            filtered = zones
        } else if case .here(let zone) = urlMatch {
            filtered = [zone]
        } else {
            if lowercasedNames?.version != zonesVersion {
                lowercasedNames = (zonesVersion, zones.map { $0.name.lowercased() })
            }
            let names = lowercasedNames?.names ?? []
            let query = key.search.lowercased()
            filtered = zip(zones, names).filter { $0.1.contains(query) }.map(\.0)
        }

        var position: [String: Int] = [:]
        for (index, id) in key.favoriteOrder.enumerated() { position[id] = index }
        func ordered(_ list: [Zone]) -> [Zone] {
            list.compactMap { zone in position[zone.id].map { (zone, $0) } }
                .sorted { $0.1 < $1.1 }
                .map(\.0)
        }

        return Snapshot(
            key: key,
            filteredZones: filtered,
            favorites: ordered(filtered),
            allFavorites: ordered(zones),
            nonFavoriteGroups: Self.groups(filtered.filter { position[$0.id] == nil })
                .map { AccountGroup(id: $0.id, name: $0.name, zones: $0.zones) },
            hasMultipleAccounts: Set(zones.compactMap(\.accountID)).count > 1,
            accountPurgeTargets: Self.groups(zones)
                .map { AccountPurgeTarget(id: $0.id, name: $0.name, zones: $0.zones) },
            urlMatch: urlMatch
        )
    }

    /// The cached zones of the other saved accounts (no request).
    private func otherAccountsZones() -> [(id: String, label: String, zones: [Zone])] {
        let current = resolvedAccountID
        return appState.accounts.compactMap { account in
            guard account.id != current else { return nil }
            let zones = appState.zoneLists[account.id]?.allZones
                ?? zoneCache.load(accountID: account.id)?.zones ?? []
            return zones.isEmpty ? nil : (account.id, account.label, zones)
        }
    }

    /// Zones bucketed by Cloudflare account, sorted by account name.
    private static func groups(_ zones: [Zone]) -> [(id: String, name: String, zones: [Zone])] {
        var buckets: [String: (name: String, zones: [Zone])] = [:]
        for zone in zones {
            let id = zone.accountID ?? "__unknown__"
            let name = zone.accountName ?? zone.accountID ?? ""
            buckets[id, default: (name: name, zones: [])].zones.append(zone)
        }
        return buckets
            .map { (id: $0.key, name: $0.value.name, zones: $0.value.zones) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var filteredZones: [Zone] { snapshot.filteredZones }

    /// Favorites matching the search, in the user's order.
    var favorites: [Zone] { snapshot.favorites }

    /// Every favorite of the loaded zones, ignoring the search. Bulk actions
    /// labelled "all favorites" use this one.
    var allFavorites: [Zone] { snapshot.allFavorites }

    var nonFavoriteGroups: [AccountGroup] { snapshot.nonFavoriteGroups }

    var hasMultipleAccounts: Bool { snapshot.hasMultipleAccounts }

    /// Every Cloudflare account reachable through the active token,
    /// packaged as AccountPurgeSheet input. Empty while zones are still
    /// loading; sorted by display name for stable menu ordering.
    var accountPurgeTargets: [AccountPurgeTarget] { snapshot.accountPurgeTargets }

    private func scheduleSearch() {
        searchTask?.cancel()
        // Clearing the search applies at once; typing waits for a pause.
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            applySearchNow()
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.applySearchNow()
        }
    }

    /// Applies `searchText` without waiting (tests, programmatic changes).
    func applySearchNow() {
        searchTask?.cancel()
        if appliedSearch != searchText { appliedSearch = searchText }
    }

    private var resolvedAccountID: String? { accountID ?? appState.activeAccount?.id }

    private var zoneService: ZoneServicing {
        guard let accountID else { return appState.zoneService }
        return appState.zoneService(forAccountID: accountID)
    }

    /// Stale-while-revalidate: zones fetched less than `freshness` ago are
    /// left alone; older ones stay on screen while a background fetch runs.
    /// Coming back to the tab or the account no longer reloads from scratch.
    func loadIfNeeded(now: Date = Date()) async {
        if let lastRefreshAt, !isFromCache, !allZones.isEmpty,
           now.timeIntervalSince(lastRefreshAt) < Self.freshness {
            return
        }
        await load()
    }

    /// Two-phase load: read the on-disk cache synchronously so the list
    /// paints instantly on subsequent launches, then fire a background
    /// fetch to pick up any server-side changes. Only swap the on-screen
    /// data if the fetch returned something materially different.
    func load() async {
        let accountID = resolvedAccountID

        // Stage 1 — optimistic paint from what is already in memory, or
        // from the on-disk cache.
        var servedCache = !allZones.isEmpty
        if !servedCache, let accountID,
           let cached = zoneCache.load(accountID: accountID),
           !cached.zones.isEmpty {
            allZones = cached.zones
            adoptInitialFavoritesOrder(cached.zones)
            state = .loaded(zones: cached.zones)
            if expandedAccountIDs.isEmpty {
                expandedAccountIDs = Set(cached.zones.compactMap(\.accountID))
            }
            lastRefreshAt = cached.fetchedAt
            isFromCache = true
            servedCache = true
        } else {
            state = .loading
        }

        // Stage 2 — fetch live zones in parallel with the CloudKit
        // favorites reconcile. Anything that lands updates `allZones`
        // but we only rewrite `state` when the set changed — avoids a
        // gratuitous re-render when the cache matched the server.
        isRefreshing = true
        defer { isRefreshing = false }

        syncFavoritesInBackground()
        do {
            // Pass nil: the token already filters visibility, so /zones returns
            // every zone the token can touch across all Cloudflare accounts.
            let zones = try await zoneService.fetchAllZones(accountID: nil)
            adoptInitialFavoritesOrder(zones)

            if zones != allZones || state != .loaded(zones: zones) {
                allZones = zones
                state = zones.isEmpty ? .empty : .loaded(zones: zones)
                if expandedAccountIDs.isEmpty {
                    expandedAccountIDs = Set(zones.compactMap(\.accountID))
                }
            }
            lastRefreshAt = Date()
            isFromCache = false

            if let accountID {
                try? zoneCache.save(accountID: accountID, zones: zones)
            }
        } catch {
            // Auth and certificate-pinning errors always surface, even over
            // cached data — both need user action, and silent-swallowing would
            // leave the list forever stale with no signal why (a pinning
            // failure during a CA rotation or an interception must be visible).
            if servedCache && !mustSurfaceOverCache(error) {
                ErrorDisplay.log(error, operation: "zones.load.background")
            } else {
                tokenRejected = Self.isRejectedToken(error)
                state = .error(ErrorDisplay.userMessage(for: error, operation: "zones.load"))
            }
        }
    }

    nonisolated static func isRejectedToken(_ error: Error) -> Bool {
        if case .unauthorized = error as? CloudflareAPIError { return true }
        return false
    }

    private func mustSurfaceOverCache(_ error: Error) -> Bool {
        guard let apiError = error as? CloudflareAPIError else { return false }
        switch apiError {
        case .unauthorized, .forbidden, .certificatePinningFailed: return true
        default: return false
        }
    }

    func refresh() async {
        // Skip the cache paint — user explicitly asked for fresh data.
        isRefreshing = true
        defer { isRefreshing = false }

        let accountID = resolvedAccountID
        syncFavoritesInBackground()
        do {
            let zones = try await zoneService.fetchAllZones(accountID: nil)
            adoptInitialFavoritesOrder(zones)
            allZones = zones
            state = zones.isEmpty ? .empty : .loaded(zones: zones)
            if expandedAccountIDs.isEmpty {
                expandedAccountIDs = Set(zones.compactMap(\.accountID))
            }
            lastRefreshAt = Date()
            isFromCache = false
            if let accountID {
                try? zoneCache.save(accountID: accountID, zones: zones)
            }
        } catch {
            tokenRejected = Self.isRejectedToken(error)
            state = .error(ErrorDisplay.userMessage(for: error, operation: "zones.refresh"))
        }
    }

    /// Favorites sync never blocks the zone list: the repository is
    /// observable, so whatever the sync changes shows up when it lands.
    private func syncFavoritesInBackground() {
        Task { [favoritesRepository] in await favoritesRepository.sync() }
    }

    private func adoptInitialFavoritesOrder(_ zones: [Zone]) {
        var names: [String: String] = [:]
        for zone in zones { names[zone.id] = zone.name }
        favoritesRepository.adoptInitialOrderIfNeeded(names: names)
    }

    /// Marks or unmarks a favorite everywhere at once and, when given an
    /// undo manager, registers the inverse (⌘Z on Mac, shake on iPhone).
    func toggleFavorite(_ zone: Zone, undoManager: UndoManager? = nil) {
        FavoriteActions.toggle(zoneID: zone.id, in: favoritesRepository, undoManager: undoManager)
    }

    func isFavorite(_ zone: Zone) -> Bool {
        favoritesRepository.isFavorite(zone.id)
    }

    /// Moves a favorite up (negative) or down among the favorites on screen.
    func moveFavorite(_ zone: Zone, by offset: Int) {
        favoritesRepository.move(zoneID: zone.id, by: offset, among: allFavorites.map(\.id))
    }

    /// Whether `moveFavorite(zone, by: offset)` would do anything.
    func canMoveFavorite(_ zone: Zone, by offset: Int) -> Bool {
        let ids = allFavorites.map(\.id)
        guard let index = ids.firstIndex(of: zone.id) else { return false }
        return ids.indices.contains(index + offset)
    }

    func toggleExpanded(accountID: String) {
        if expandedAccountIDs.contains(accountID) {
            expandedAccountIDs.remove(accountID)
        } else {
            expandedAccountIDs.insert(accountID)
        }
    }
}
