import XCTest
import EditionKit
@testable import FlarePurge
import CloudflareKit

/// The extension points the app offers to its edition (`HostContext`,
/// `Slot.purgeModes`). Runs against whichever edition the project links:
/// with no active entitlement every edition must behave like the free one.
@MainActor
final class EditionHostTests: XCTestCase {
    private func makeState(demo: Bool = false, history: PurgeHistoryStore? = nil) -> AppState {
        AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore(),
            purgeHistory: history ?? PurgeHistoryStore(fileURL: nil),
            demoMode: demo
        )
    }

    private let zone = ZoneReference(id: "z1", name: "example.com", accountID: nil, planName: "Free Website")

    func test_withoutAnActiveEntitlementTheEditionAddsNoPurgeModes() throws {
        let state = makeState()
        guard !state.edition.entitlement.grantsAccess else {
            throw XCTSkip("Launched with an entitlement override")
        }
        XCTAssertTrue(state.edition.contributions(for: .purgeModes, context: SlotContext(zone: zone)).isEmpty)
        for slot in Slot.allCases {
            XCTAssertTrue(state.edition.contributions(for: slot).isEmpty, "\(slot)")
        }
    }

    func test_demoRunsGetACannedSuccessWithoutTheNetwork() async throws {
        let state = makeState(demo: true)
        let data = try await state.postToZone("z1", endpoint: "purge_cache", json: Data("{}".utf8), accountID: nil)
        let response = try JSONDecoder().decode(APIResponse<CachePurgeResult>.self, from: data)
        XCTAssertTrue(response.success)
        XCTAssertNotNil(response.result?.id)
    }

    func test_endpointsOutsideOneZoneSegmentAreRejected() async {
        let state = makeState(demo: true)
        for (zoneID, endpoint) in [("z1", "../accounts"), ("z1", "dns_records/x"), ("z1", ""), ("a/b", "purge_cache"), ("", "purge_cache")] {
            do {
                _ = try await state.postToZone(zoneID, endpoint: endpoint, json: Data("{}".utf8), accountID: nil)
                XCTFail("\(zoneID) \(endpoint) should be rejected")
            } catch {
                XCTAssertTrue(error is CloudflareAPIError)
            }
        }
    }

    func test_editionEntriesAreRecordedInTheHistoryWithTheAccountLabel() throws {
        let history = PurgeHistoryStore(fileURL: nil)
        let state = makeState(history: history)
        let account = StoredAccount(id: "acc1", cloudflareAccountID: "cf1", label: "Work", tokenKeychainAccount: "cfToken-acc1")
        try state.addAccount(account)
        history.rememberNames(of: [Zone(id: "z1", name: "example.com", status: "active")])

        state.recordInHistory(HistoryEntry(zoneID: "z1", accountID: nil, summary: "3 things", systemImage: "star", failure: nil))
        state.recordInHistory(HistoryEntry(zoneID: "z1", accountID: "acc1", summary: "1 thing", systemImage: "star", failure: "Nope"))

        XCTAssertEqual(history.events.count, 2)
        XCTAssertEqual(history.events[1].kind, .described(summary: "3 things", systemImage: "star"))
        XCTAssertEqual(history.events[1].zoneName, "example.com")
        XCTAssertEqual(history.events[1].accountLabel, "Work")
        XCTAssertEqual(history.events[1].outcome, .ok)
        XCTAssertEqual(history.events[0].outcome, .failed("Nope"))
        XCTAssertEqual(PurgeHistoryRow.kindText(history.events[0].kind), "1 thing")
        XCTAssertNotNil(history.lastSuccessfulPurge(zoneID: "z1"))
    }

    func test_userMessageUsesTheAppsWording() {
        let state = makeState()
        XCTAssertEqual(state.userMessage(for: CloudflareAPIError.networkUnavailable),
                       ErrorDisplay.message(for: CloudflareAPIError.networkUnavailable))
    }

    func test_describedEventsSurviveARoundTripAndOldHistoryStillDecodes() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("EditionHostTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("purge-history.json")
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let event = PurgeHistoryStore.Event(zoneID: "z1", kind: .described(summary: "2 things", systemImage: "star"),
                                            timestamp: Date(timeIntervalSince1970: 1_800_000_000), outcome: .ok)
        let decoded = try decoder.decode(PurgeHistoryStore.Event.self, from: encoder.encode(event))
        XCTAssertEqual(decoded.kind, event.kind)

        // A history written before this case existed.
        let old = try encoder.encode([PurgeHistoryStore.Event(zoneID: "z2", kind: .hosts(count: 2),
                                                              timestamp: Date(), outcome: .ok)])
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try old.write(to: tempURL)
        XCTAssertEqual(PurgeHistoryStore(fileURL: tempURL).events.first?.kind, .hosts(count: 2))
    }

    func test_demoRunsNeverSendReadRequestsOrGraphQL() async {
        let state = makeState(demo: true)
        do {
            _ = try await state.getFromZone("z1", path: "group/item", accountID: nil)
            XCTFail("Demo runs must not reach the network")
        } catch {
            XCTAssertEqual(error as? CloudflareAPIError, .networkUnavailable)
        }
        do {
            _ = try await state.postGraphQL(json: Data("{}".utf8), accountID: nil)
            XCTFail("Demo runs must not reach the network")
        } catch {
            XCTAssertEqual(error as? CloudflareAPIError, .networkUnavailable)
        }
    }

    func test_zonePathsOutsideTheZoneAreRejected() async {
        let state = makeState(demo: true)
        for (zoneID, path) in [("z1", "../accounts"), ("z1", "/x"), ("z1", "a//b"), ("z1", "x?y=1"), ("a/b", ""), ("", "")] {
            do {
                _ = try await state.getFromZone(zoneID, path: path, accountID: nil)
                XCTFail("\(zoneID) \(path) should be rejected")
            } catch {
                XCTAssertEqual(error as? CloudflareAPIError, .unknown("Invalid zone path"), "\(zoneID) \(path)")
            }
        }
    }

    func test_purgeHistoryOfAZoneIsReadNewestFirst() {
        let history = PurgeHistoryStore(fileURL: nil)
        let state = makeState(history: history)
        history.record(zoneID: "z1", kind: .everything)
        history.record(zoneID: "z2", kind: .hosts(count: 2))
        history.record(zoneID: "z1", kind: .described(summary: "Two things", systemImage: "star"), outcome: .failed("No"))

        let records = state.purgeHistory(forZone: "z1", limit: 10)
        XCTAssertEqual(records.map(\.summary).last, PurgeHistoryRow.kindText(.everything))
        XCTAssertEqual(records.first?.summary, "Two things")
        XCTAssertEqual(records.map(\.succeeded), [false, true])
        XCTAssertEqual(state.purgeHistory(forZone: "z1", limit: 1).count, 1)
        XCTAssertTrue(state.purgeHistory(forZone: "nope", limit: 10).isEmpty)
    }
}
