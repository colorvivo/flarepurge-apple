import Foundation
import CloudflareKit
import EditionKit

/// The source of the purge running in the current task, for the history
/// (`AppState.makeHistoryRecorder`). Set around a purge started from a link.
enum PurgeSourceContext {
    @TaskLocal static var label: String?
}

/// What the app shows over its main screen.
enum RootSheet: Identifiable {
    /// A zone opened from a link.
    case zone(Zone)
    /// A purge asked for by a link, waiting for the user's confirmation.
    case purge(LinkPurgeRequest)
    /// A view of the linked edition (`HostContext.present`).
    case edition(Contribution)

    var id: String {
        switch self {
        case .zone(let zone): return "zone-\(zone.id)"
        case .purge(let request): return "purge-\(request.id)"
        case .edition(let contribution): return "edition-\(contribution.id)"
        }
    }
}

/// A `flarepurge://purge` link matched to a zone of a saved account.
struct LinkPurgeRequest: Identifiable, Equatable {
    let id = UUID()
    let zone: Zone
    /// The saved account the zone was listed with.
    let accountID: String
    let scope: PurgeLink.Scope
    /// The history's name for where the link came from.
    let sourceLabel: String
}

/// Why a link could not be followed.
enum LinkProblem: Error, Identifiable, Equatable {
    case invalid
    case noAccount
    case zoneNotFound
    case mixedZones
    case unsupported

    var id: Self { self }

    var message: String {
        switch self {
        case .invalid:
            return String(localized: "link.problem.invalid",
                          defaultValue: "This FlarePurge link isn't valid. Nothing was done.")
        case .noAccount:
            return String(localized: "link.problem.noAccount",
                          defaultValue: "Add a Cloudflare account to FlarePurge first, then open the link again.")
        case .zoneNotFound:
            return String(localized: "link.problem.zoneNotFound",
                          defaultValue: "None of your accounts has a zone for this link. Nothing was done.")
        case .mixedZones:
            return String(localized: "link.problem.mixedZones",
                          defaultValue: "The URLs in this link belong to different zones. Purge them one zone at a time.")
        case .unsupported:
            return String(localized: "link.problem.unsupported",
                          defaultValue: "This version of FlarePurge can't open this link.")
        }
    }
}

extension AppState {
    /// Follows a `flarepurge://` link. Never purges: a purge link opens the
    /// confirmation sheet. Returns `false` when the link was refused (the
    /// reason is in `linkProblem`).
    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
        guard let link = DeepLink.parse(url) else {
            linkProblem = .invalid
            return false
        }
        if case .edition = link {
            if edition.handle(url: url) { return true }
            linkProblem = .unsupported
            return false
        }
        guard case .authenticated = authStatus, !accounts.isEmpty else {
            linkProblem = .noAccount
            return false
        }
        switch link {
        case .zone(let id, let accountID):
            guard let match = findZone(id: id, accountID: accountID) else {
                linkProblem = .zoneNotFound
                return false
            }
            if match.accountID != activeAccount?.id {
                switchToAccount(id: match.accountID, search: "")
            }
            rootSheet = .zone(match.zone)
            return true
        case .purge(let purge):
            switch resolve(purge) {
            case .success(let request):
                rootSheet = .purge(request)
                return true
            case .failure(let problem):
                linkProblem = problem
                return false
            }
        case .edition:
            return false
        }
    }

    /// Matches a purge link to a zone: by ID when the link names one, else
    /// from the URLs' host (every URL must belong to the same zone).
    func resolve(_ link: PurgeLink) -> Result<LinkPurgeRequest, LinkProblem> {
        let label = link.source.flatMap { edition.purgeSourceLabel($0) }
            ?? String(localized: "link.source.link", defaultValue: "Link")
        let match: (zone: Zone, accountID: String)?
        if let zoneID = link.zoneID {
            match = findZone(id: zoneID, accountID: link.accountID)
        } else if case .urls(let urls) = link.scope {
            let candidates = zonesByAccount(preferring: link.accountID)
            let matches = urls.map { url -> (zone: Zone, accountID: String)? in
                guard let host = ZoneLookup.host(in: url.absoluteString) else { return nil }
                return ZoneLookup.bestMatch(forHost: host, in: candidates, name: \.zone.name)
            }
            guard let first = matches.first ?? nil else { return .failure(.zoneNotFound) }
            guard matches.allSatisfy({ $0?.zone.id == first.zone.id && $0?.accountID == first.accountID }) else {
                return .failure(.mixedZones)
            }
            match = first
        } else {
            match = nil
        }
        guard let match else { return .failure(.zoneNotFound) }
        if case .urls(let urls) = link.scope {
            // A zone given by ID must still own every URL.
            let zoneName = ZoneLookup.normalizedDomain(match.zone.name) ?? match.zone.name
            for url in urls {
                guard let host = ZoneLookup.host(in: url.absoluteString),
                      host == zoneName || host.hasSuffix("." + zoneName) else { return .failure(.mixedZones) }
            }
        }
        return .success(LinkPurgeRequest(zone: match.zone, accountID: match.accountID, scope: link.scope, sourceLabel: label))
    }

    /// Zones of every saved account (the active one first, or `preferred`).
    func zonesByAccount(preferring preferred: String? = nil) -> [(zone: Zone, accountID: String)] {
        let first = preferred ?? activeAccount?.id
        let ordered = accounts.filter { $0.id == first } + accounts.filter { $0.id != first }
        return ordered.flatMap { account in
            knownZones(accountID: account.id).map { (zone: $0, accountID: account.id) }
        }
    }

    /// The zones listed for an account this session, or its cached list.
    func knownZones(accountID: String) -> [Zone] {
        if let loaded = zoneLists[accountID]?.allZones, !loaded.isEmpty { return loaded }
        return zoneCache.load(accountID: accountID)?.zones ?? []
    }

    private func findZone(id: String, accountID: String?) -> (zone: Zone, accountID: String)? {
        zonesByAccount(preferring: accountID).first { candidate in
            candidate.zone.id == id && (accountID == nil || candidate.accountID == accountID)
        }
    }

    /// Moves entries that app extensions left in the shared inbox into the
    /// purge history.
    func drainHistoryInbox(_ inbox: HistoryInbox? = AppState.sharedHistoryInbox()) {
        guard !isDemoMode, let inbox else { return }
        for entry in inbox.drain() {
            purgeHistory.record(
                zoneID: entry.zoneID,
                zoneName: entry.zoneName ?? purgeHistory.knownName(of: entry.zoneID),
                accountLabel: accounts.first(where: { $0.id == entry.accountID })?.label,
                kind: .described(summary: entry.summary, systemImage: entry.systemImage),
                outcome: entry.failure.map { .failed($0) } ?? .ok,
                timestamp: entry.date,
                source: entry.source
            )
        }
    }

    /// The inbox in the App Group container, when the build has one.
    nonisolated static func sharedHistoryInbox(fileManager: FileManager = .default) -> HistoryInbox? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: Constants.App.appGroupID)
            .map { HistoryInbox(container: $0) }
    }
}
