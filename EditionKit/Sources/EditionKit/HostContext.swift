import Foundation

/// What the app offers to its edition.
///
/// An edition never opens its own network connection or reads tokens:
/// whatever it needs from Cloudflare comes through this context, with the
/// app's certificate pinning, kill switch, rate limiter and error messages.
/// Members are added here when an edition needs them, not before.
@MainActor
public protocol HostContext: AnyObject {
    /// IDs of the saved accounts, in the app's order.
    var accountIDs: [String] { get }
    /// ID of the active account, if any.
    var activeAccountID: String? { get }
    /// The name the user gave a saved account, if it exists.
    func accountLabel(_ accountID: String) -> String?
    /// Whether this launch pins `api.cloudflare.com` (false while the remote
    /// kill switch has pinning off).
    var certificatePinningActive: Bool { get }
    /// True for screenshot/demo runs, which must not touch real data.
    var isDemoMode: Bool { get }

    /// Sends `body` (JSON) as an authenticated `POST` to
    /// `/zones/{zoneID}/{endpoint}` of the Cloudflare API, with the token of
    /// `accountID` (the active account when `nil`), and returns the raw body
    /// of the `2xx` response.
    ///
    /// - `endpoint` is a single path segment of lowercase letters and
    ///   underscores; anything else is rejected before sending.
    /// - Errors are `CloudflareAPIError` values (CloudflareKit). A rate limit
    ///   (`429`) is not retried here: it is thrown at once, so the caller
    ///   can show the wait.
    /// - Demo runs never reach the network: they get a canned success.
    func postToZone(_ zoneID: String, endpoint: String, json body: Data, accountID: String?) async throws -> Data

    /// Sends an authenticated `GET` to `/zones/{zoneID}` or
    /// `/zones/{zoneID}/{path}` of the Cloudflare API, with the token of
    /// `accountID` (the active account when `nil`), and returns the raw body
    /// of the `2xx` response.
    ///
    /// - `path` is empty (the zone itself) or path segments of lowercase
    ///   letters and underscores separated by `/` (see
    ///   `ZoneEndpointName.isValidPath`); anything else is rejected before
    ///   sending.
    /// - Errors are `CloudflareAPIError` values; a `429` is thrown at once.
    /// - Demo runs never reach the network: they throw
    ///   `CloudflareAPIError.networkUnavailable`.
    func getFromZone(_ zoneID: String, path: String, accountID: String?) async throws -> Data

    /// Sends `body` (a JSON GraphQL request: `query` and `variables`) as an
    /// authenticated `POST` to `/graphql` of the Cloudflare API, with the
    /// token of `accountID` (the active account when `nil`), and returns the
    /// raw body of the `2xx` response. GraphQL reports some errors inside a
    /// `200` body (`errors`); reading them is the caller's job.
    ///
    /// - Errors are `CloudflareAPIError` values; a `429` is thrown at once.
    /// - Demo runs never reach the network: they throw
    ///   `CloudflareAPIError.networkUnavailable`.
    func postGraphQL(json body: Data, accountID: String?) async throws -> Data

    /// The device's purge history for one zone, newest first, at most
    /// `limit` entries (the same history the app shows).
    func purgeHistory(forZone zoneID: String, limit: Int) -> [PurgeRecord]

    /// Adds an entry to the device's purge history, as the app does for its
    /// own purges.
    func recordInHistory(_ entry: HistoryEntry)

    /// The message the app shows for an error (localized, without
    /// sensitive details), so editions word failures like the app does.
    func userMessage(for error: Error) -> String

    /// Every zone of every saved account that the app has listed (loaded
    /// this session or kept in its zone cache), in the app's account order.
    /// `accountID` is the app account each zone was listed with.
    var listedZones: [ZoneReference] { get }

    /// IDs of the zones marked as favorites.
    var favoriteZoneIDs: Set<String> { get }

    /// Shows `contribution`'s view in a sheet over the app (for example,
    /// for a link the edition handled).
    func present(_ contribution: Contribution)

    /// Handles a `flarepurge://` link as if another app had opened it:
    /// the app's own routes, or the edition's.
    func open(_ url: URL)
}

/// One purge-history entry recorded by an edition.
public struct HistoryEntry: Equatable, Sendable, Codable {
    public let zoneID: String
    /// Account the purge used; the active account when `nil`.
    public let accountID: String?
    /// What was done, already localized, e.g. "Hosts · 2".
    public let summary: String
    /// SF Symbol name shown next to the entry.
    public let systemImage: String
    /// `nil` when it succeeded; else the message shown for the failure.
    public let failure: String?
    /// Where the purge was started, already localized (e.g. a short name
    /// of the screen or extension), when not from the app's own screens.
    public let source: String?
    /// When it happened; `nil` means now.
    public let date: Date?
    /// Zone name, when the recorder knows it and the app may not.
    public let zoneName: String?

    public init(zoneID: String, accountID: String?, summary: String, systemImage: String, failure: String?,
                source: String? = nil, date: Date? = nil, zoneName: String? = nil) {
        self.zoneID = zoneID
        self.accountID = accountID
        self.summary = summary
        self.systemImage = systemImage
        self.failure = failure
        self.source = source
        self.date = date
        self.zoneName = zoneName
    }
}

/// One entry of the device's purge history, as the app recorded it.
public struct PurgeRecord: Equatable, Sendable {
    public let date: Date
    /// What was done, already localized.
    public let summary: String
    public let succeeded: Bool

    public init(date: Date, summary: String, succeeded: Bool) {
        self.date = date
        self.summary = summary
        self.succeeded = succeeded
    }
}

/// Validation shared by every `HostContext`.
public enum ZoneEndpointName {
    /// `true` for one path segment of lowercase ASCII letters and
    /// underscores (e.g. "purge_cache").
    public static func isValid(_ endpoint: String) -> Bool {
        !endpoint.isEmpty && endpoint.utf8.count <= 64
            && endpoint.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || $0 == "_" }
    }

    /// `true` for an empty path or up to four valid segments separated by
    /// `/` (e.g. "settings/browser_cache_ttl"), without leading, trailing or
    /// repeated slashes.
    public static func isValidPath(_ path: String) -> Bool {
        if path.isEmpty { return true }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        return segments.count <= 4 && segments.allSatisfy { isValid(String($0)) }
    }
}
