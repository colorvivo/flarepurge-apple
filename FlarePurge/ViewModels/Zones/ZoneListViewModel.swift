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
    var searchText: String = ""
    var favoriteIDs: Set<String> = []
    var expandedAccountIDs: Set<String> = []
    var isRefreshing: Bool = false
    var lastRefreshAt: Date?

    var allZones: [Zone] = []
    /// True while the painted list comes from the on-disk cache and the
    /// background fetch hasn't landed yet. Surfaced in the header so the
    /// user knows they're looking at a possibly-stale snapshot.
    var isFromCache: Bool = false
    private let appState: AppState
    private let favoritesRepository: FavoritesRepository
    private let zoneCache: ZoneCaching

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    /// Locale-aware relative label for `lastRefreshAt` ("5 min ago",
    /// "hace 2 h"). Recomputed each time the view reads it — no
    /// auto-ticking, but it refreshes on every load/refresh cycle which
    /// is when the user care about it.
    var lastRefreshLabel: String? {
        guard let when = lastRefreshAt else { return nil }
        return Self.relativeFormatter.localizedString(for: when, relativeTo: Date())
    }

    init(appState: AppState) {
        self.appState = appState
        self.favoritesRepository = appState.favoritesRepository
        self.zoneCache = appState.zoneCache
        self.favoriteIDs = appState.favoritesRepository.currentIDs()
    }

    var filteredZones: [Zone] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty { return allZones }
        return allZones.filter { $0.name.lowercased().contains(trimmed) }
    }

    var favorites: [Zone] {
        filteredZones.filter { favoriteIDs.contains($0.id) }
    }

    var nonFavoriteGroups: [AccountGroup] {
        let nonFavorites = filteredZones.filter { !favoriteIDs.contains($0.id) }
        var buckets: [String: (name: String, zones: [Zone])] = [:]
        for zone in nonFavorites {
            let id = zone.accountID ?? "__unknown__"
            let name = zone.accountName ?? zone.accountID ?? ""
            if buckets[id] == nil {
                buckets[id] = (name: name, zones: [])
            }
            buckets[id]?.zones.append(zone)
        }
        return buckets
            .map { AccountGroup(id: $0.key, name: $0.value.name, zones: $0.value.zones) }
            .sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    var hasMultipleAccounts: Bool {
        Set(allZones.compactMap(\.accountID)).count > 1
    }

    /// Every Cloudflare account reachable through the active token,
    /// packaged as AccountPurgeSheet input. Empty while zones are still
    /// loading; sorted by display name for stable menu ordering.
    var accountPurgeTargets: [AccountPurgeTarget] {
        var buckets: [String: (name: String, zones: [Zone])] = [:]
        for zone in allZones {
            let id = zone.accountID ?? "__unknown__"
            let name = zone.accountName ?? zone.accountID ?? ""
            if buckets[id] == nil {
                buckets[id] = (name: name, zones: [])
            }
            buckets[id]?.zones.append(zone)
        }
        return buckets
            .map { AccountPurgeTarget(id: $0.key, name: $0.value.name, zones: $0.value.zones) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Two-phase load: read the on-disk cache synchronously so the list
    /// paints instantly on subsequent launches, then fire a background
    /// fetch to pick up any server-side changes. Only swap the on-screen
    /// data if the fetch returned something materially different.
    func load() async {
        let accountID = appState.activeAccount?.id

        // Stage 1 — optimistic paint from cache (if any).
        var servedCache = false
        if let accountID,
           let cached = zoneCache.load(accountID: accountID),
           !cached.zones.isEmpty {
            allZones = cached.zones
            favoriteIDs = favoritesRepository.currentIDs()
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

        async let reconcile: Void = favoritesRepository.reconcile()
        do {
            // Pass nil: the token already filters visibility, so /zones returns
            // every zone the token can touch across all Cloudflare accounts.
            let zones = try await appState.zoneService.fetchAllZones(accountID: nil)
            await reconcile
            favoriteIDs = favoritesRepository.currentIDs()

            if zones != allZones {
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
            await reconcile
            favoriteIDs = favoritesRepository.currentIDs()
            // Auth errors always surface, even over cached data — the
            // token needs user action and silent-swallowing would leave
            // the list forever stale with no signal why.
            if servedCache && !isAuthError(error) {
                ErrorDisplay.log(error, operation: "zones.load.background")
            } else {
                state = .error(ErrorDisplay.userMessage(for: error, operation: "zones.load"))
            }
        }
    }

    private func isAuthError(_ error: Error) -> Bool {
        guard let apiError = error as? CloudflareAPIError else { return false }
        switch apiError {
        case .unauthorized, .forbidden: return true
        default: return false
        }
    }

    func refresh() async {
        // Skip the cache paint — user explicitly asked for fresh data.
        isRefreshing = true
        defer { isRefreshing = false }

        let accountID = appState.activeAccount?.id
        async let reconcile: Void = favoritesRepository.reconcile()
        do {
            let zones = try await appState.zoneService.fetchAllZones(accountID: nil)
            await reconcile
            favoriteIDs = favoritesRepository.currentIDs()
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
            await reconcile
            favoriteIDs = favoritesRepository.currentIDs()
            state = .error(ErrorDisplay.userMessage(for: error, operation: "zones.refresh"))
        }
    }

    /// Optimistic in-memory toggle. The canonical write (UserDefaults +
    /// CloudKit) happens asynchronously via the repository; UI updates are
    /// immediate so users never see a lag when tapping the star.
    func toggleFavorite(_ zone: Zone) {
        let wantsFavorite: Bool
        if favoriteIDs.contains(zone.id) {
            favoriteIDs.remove(zone.id)
            wantsFavorite = false
        } else {
            favoriteIDs.insert(zone.id)
            wantsFavorite = true
        }
        Task { [favoritesRepository, zoneID = zone.id] in
            await favoritesRepository.setFavorite(zoneID: zoneID, isFavorite: wantsFavorite)
        }
    }

    func isFavorite(_ zone: Zone) -> Bool {
        favoriteIDs.contains(zone.id)
    }

    func toggleExpanded(accountID: String) {
        if expandedAccountIDs.contains(accountID) {
            expandedAccountIDs.remove(accountID)
        } else {
            expandedAccountIDs.insert(accountID)
        }
    }
}
