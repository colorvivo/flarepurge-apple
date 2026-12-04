import Foundation
import CloudflareKit
import EditionKit

/// What the app offers to its edition. See `HostContext`.
extension AppState: HostContext {
    var accountIDs: [String] { accounts.map(\.id) }
    var activeAccountID: String? { activeAccount?.id }

    func accountLabel(_ accountID: String) -> String? {
        accounts.first(where: { $0.id == accountID })?.label
    }

    func postToZone(_ zoneID: String, endpoint: String, json body: Data, accountID: String?) async throws -> Data {
        guard ZoneEndpointName.isValid(endpoint), !zoneID.isEmpty, !zoneID.contains("/") else {
            throw CloudflareAPIError.unknown("Invalid zone endpoint")
        }
        // Screenshot/demo runs have no real token: never reach the network.
        if isDemoMode {
            try await Task.sleep(for: .milliseconds(400))
            return Self.demoZoneResponse
        }
        // Same pinned session, rate limiter and error mapping as every other
        // request of the app; the 429 comes back at once so the caller can
        // show the wait.
        return try await apiClient(forAccountID: accountID).postData(
            "\(Endpoints.zones)/\(zoneID)/\(endpoint)",
            json: body,
            retryingRateLimits: false
        )
    }

    func getFromZone(_ zoneID: String, path: String, accountID: String?) async throws -> Data {
        guard ZoneEndpointName.isValidPath(path), !zoneID.isEmpty, !zoneID.contains("/") else {
            throw CloudflareAPIError.unknown("Invalid zone path")
        }
        // Demo runs have no real token: never reach the network.
        if isDemoMode { throw CloudflareAPIError.networkUnavailable }
        let full = path.isEmpty ? "\(Endpoints.zones)/\(zoneID)" : "\(Endpoints.zones)/\(zoneID)/\(path)"
        return try await apiClient(forAccountID: accountID).getData(full, queryItems: [], retryingRateLimits: false)
    }

    func postGraphQL(json body: Data, accountID: String?) async throws -> Data {
        if isDemoMode { throw CloudflareAPIError.networkUnavailable }
        return try await apiClient(forAccountID: accountID).postData(Endpoints.graphQL, json: body, retryingRateLimits: false)
    }

    func purgeHistory(forZone zoneID: String, limit: Int) -> [PurgeRecord] {
        purgeHistory.events(forZone: zoneID, limit: max(0, limit)).map { event in
            PurgeRecord(date: event.timestamp, summary: PurgeHistoryRow.kindText(event.kind), succeeded: event.succeeded)
        }
    }

    func recordInHistory(_ entry: HistoryEntry) {
        let accountID = entry.accountID ?? activeAccount?.id
        purgeHistory.record(
            zoneID: entry.zoneID,
            zoneName: entry.zoneName ?? purgeHistory.knownName(of: entry.zoneID),
            accountLabel: accounts.first(where: { $0.id == accountID })?.label,
            kind: .described(summary: entry.summary, systemImage: entry.systemImage),
            outcome: entry.failure.map { .failed($0) } ?? .ok,
            timestamp: entry.date,
            source: entry.source
        )
    }

    var listedZones: [ZoneReference] {
        accounts.flatMap { account in
            knownZones(accountID: account.id).map { zone in
                ZoneReference(id: zone.id, name: zone.name, accountID: account.id, planName: zone.planName,
                              developmentModeEndsAt: zone.developmentModeEndsAt)
            }
        }
    }

    var favoriteZoneIDs: Set<String> { favoritesRepository.currentIDs() }

    func present(_ contribution: Contribution) {
        rootSheet = .edition(contribution)
    }

    func open(_ url: URL) {
        handleOpenURL(url)
    }

    func userMessage(for error: Error) -> String {
        ErrorDisplay.userMessage(for: error, operation: "edition.request")
    }

    /// What Cloudflare answers to an accepted zone request, for demo runs.
    static let demoZoneResponse = Data(#"{"success":true,"errors":[],"messages":[],"result":{"id":"demo0000000000000000000000000000"}}"#.utf8)
}
