import XCTest
import EditionKit
import CloudflareKit
@testable import FlarePurge

/// flarepurge:// links in the app: they are validated, matched to a saved
/// zone and only ever open a confirmation sheet; nothing is purged.
@MainActor
final class DeepLinkRoutingTests: XCTestCase {
    private let zones = [
        Zone(id: "aaa111", name: "example.com", status: "active", accountID: "cfA"),
        Zone(id: "bbb222", name: "shop.example.com", status: "active", accountID: "cfA"),
    ]
    private let otherZones = [Zone(id: "ccc333", name: "other.org", status: "active", accountID: "cfB")]

    private func makeState(history: PurgeHistoryStore? = nil, signedIn: Bool = true) throws -> AppState {
        let history = history ?? PurgeHistoryStore(fileURL: nil)
        let cache = InMemoryZoneCache()
        let state = AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore(),
            favoritesRepository: FavoritesRepository(local: VolatileUserDefaults(), cloud: nil),
            zoneCache: cache,
            purgeHistory: history,
            demoMode: false
        )
        guard signedIn else { return state }
        try cache.save(accountID: "acc2", zones: otherZones)
        try cache.save(accountID: "acc1", zones: zones)
        try state.addAccount(StoredAccount(id: "acc2", cloudflareAccountID: "cfB", label: "Client", tokenKeychainAccount: "t2"))
        try state.addAccount(StoredAccount(id: "acc1", cloudflareAccountID: "cfA", label: "Agency", tokenKeychainAccount: "t1"))
        return state
    }

    private func url(_ text: String) -> URL { URL(string: text)! }

    func test_aPurgeLinkOpensTheConfirmationSheetAndNeverPurges() throws {
        let history = PurgeHistoryStore(fileURL: nil)
        let state = try makeState(history: history)
        XCTAssertTrue(state.handleOpenURL(url("flarepurge://purge?url=https%3A%2F%2Fcdn.shop.example.com%2Fa.js&source=widget")))
        guard case .purge(let request) = state.rootSheet else { return XCTFail("No confirmation sheet") }
        XCTAssertEqual(request.zone.id, "bbb222")
        XCTAssertEqual(request.accountID, "acc1")
        XCTAssertTrue(history.events.isEmpty, "Opening a link must not purge")
    }

    func test_aURLInAnotherAccountFindsThatAccount() throws {
        let state = try makeState()
        XCTAssertTrue(state.handleOpenURL(url("flarepurge://purge?url=https%3A%2F%2Fwww.other.org%2Fx")))
        guard case .purge(let request) = state.rootSheet else { return XCTFail("No confirmation sheet") }
        XCTAssertEqual(request.accountID, "acc2")
    }

    func test_purgeEverythingNeedsAKnownZone() throws {
        let state = try makeState()
        XCTAssertTrue(state.handleOpenURL(url("flarepurge://purge?zone=aaa111&everything=1")))
        guard case .purge(let request) = state.rootSheet else { return XCTFail("No confirmation sheet") }
        XCTAssertEqual(request.scope, .everything)
        state.rootSheet = nil
        XCTAssertFalse(state.handleOpenURL(url("flarepurge://purge?zone=zzz999&everything=1")))
        XCTAssertEqual(state.linkProblem, .zoneNotFound)
        XCTAssertNil(state.rootSheet)
    }

    func test_refusedLinksSayWhyAndOpenNothing() throws {
        let state = try makeState()
        let cases: [(String, LinkProblem)] = [
            ("flarepurge://purge?url=javascript%3Aalert(1)", .invalid),
            ("https://example.com/", .invalid),
            ("flarepurge://zone/../../etc", .invalid),
            ("flarepurge://purge?url=https%3A%2F%2Funknown.net%2F", .zoneNotFound),
            ("flarepurge://purge?url=https%3A%2F%2Fexample.com%2Fa&url=https%3A%2F%2Fother.org%2Fb", .mixedZones),
            ("flarepurge://purge?zone=aaa111&url=https%3A%2F%2Fother.org%2Fb", .mixedZones),
        ]
        for (text, problem) in cases {
            state.linkProblem = nil
            XCTAssertFalse(state.handleOpenURL(url(text)), text)
            XCTAssertEqual(state.linkProblem, problem, text)
            XCTAssertNil(state.rootSheet, text)
        }
        let long = "flarepurge://purge?url=https%3A%2F%2Fexample.com%2F" + String(repeating: "a", count: 9000)
        XCTAssertFalse(state.handleOpenURL(url(long)))
        XCTAssertEqual(state.linkProblem, .invalid)
    }

    func test_linksNeedASavedAccount() throws {
        let state = try makeState(signedIn: false)
        XCTAssertFalse(state.handleOpenURL(url("flarepurge://zone?id=aaa111")))
        XCTAssertEqual(state.linkProblem, .noAccount)
    }

    func test_aZoneLinkOpensTheZone() throws {
        let state = try makeState()
        XCTAssertTrue(state.handleOpenURL(url("flarepurge://zone?id=ccc333")))
        guard case .zone(let zone) = state.rootSheet else { return XCTFail("No zone sheet") }
        XCTAssertEqual(zone.id, "ccc333")
        XCTAssertEqual(state.activeAccount?.id, "acc2", "The zone's account becomes active")
    }

    func test_editionRoutesAreRefusedWhenTheEditionDoesNotHandleThem() throws {
        let state = try makeState()
        guard !state.edition.entitlement.grantsAccess else { throw XCTSkip("Launched with an entitlement override") }
        let handled = state.handleOpenURL(url("flarepurge://unknown-route"))
        XCTAssertFalse(handled)
        XCTAssertEqual(state.linkProblem, .unsupported)
    }

    func test_extensionsHistoryIsDrainedWithItsSource() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = HistoryInbox(fileURL: dir.appendingPathComponent("history-inbox.json"))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.append(HistoryEntry(zoneID: "aaa111", accountID: "acc1", summary: "1 URL", systemImage: "link",
                                      failure: nil, source: "Share", date: date, zoneName: "example.com"))
        let history = PurgeHistoryStore(fileURL: nil)
        let state = try makeState(history: history)
        state.drainHistoryInbox(inbox)
        XCTAssertEqual(history.events.count, 1)
        XCTAssertEqual(history.events.first?.source, "Share")
        XCTAssertEqual(history.events.first?.accountLabel, "Agency")
        XCTAssertEqual(history.events.first?.timestamp, date)
        XCTAssertTrue(inbox.drain().isEmpty, "Drained entries are removed")
    }

    func test_editionHistoryEntriesKeepTheirSource() throws {
        let history = PurgeHistoryStore(fileURL: nil)
        let state = try makeState(history: history)
        state.recordInHistory(HistoryEntry(zoneID: "aaa111", accountID: "acc1", summary: "Template", systemImage: "star",
                                           failure: nil, source: "Shortcuts"))
        XCTAssertEqual(history.events.first?.source, "Shortcuts")
    }

    func test_openInCloudflarePointsAtTheZonesCachingPage() {
        XCTAssertEqual(Zone(id: "z", name: "example.com", status: "active", accountID: "0123abcd").cloudflareDashboardCachingURL?.absoluteString,
                       "https://dash.cloudflare.com/0123abcd/example.com/caching/configuration")
        XCTAssertEqual(Zone(id: "z", name: "example.com", status: "active").cloudflareDashboardCachingURL?.absoluteString,
                       "https://dash.cloudflare.com/?to=/:account/:zone/caching/configuration")
        let unsafe = Zone(id: "z", name: "example.com", status: "active", accountID: "../x").cloudflareDashboardCachingURL
        XCTAssertEqual(unsafe?.host, "dash.cloudflare.com")
        XCTAssertEqual(unsafe?.path, "/", "An unexpected account ID falls back to the placeholder form")
    }
}
