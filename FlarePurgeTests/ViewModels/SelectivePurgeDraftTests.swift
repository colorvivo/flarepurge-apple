import XCTest
@testable import FlarePurge
import CloudflareKit

final class SelectivePurgeDraftTests: XCTestCase {
    func test_multiLinePasteWithSpacesAndCommas_becomesSeparateEntries() {
        var draft = SelectivePurgeDraft(zoneName: "Example.com")
        let rejected = draft.add("https://example.com/a.css\nexample.com/b.js, https://cdn.example.com/c.png  https://example.com/a.css")
        XCTAssertTrue(rejected.isEmpty)
        XCTAssertEqual(draft.entries, [
            "https://example.com/a.css",
            "https://example.com/b.js",
            "https://cdn.example.com/c.png"
        ], "Missing scheme gets https://, duplicates are skipped")
    }

    func test_entriesOutsideTheZoneAreRejected() {
        var draft = SelectivePurgeDraft(zoneName: "example.com")
        let rejected = draft.add("https://notexample.com/x https://example.com.evil.net/y https://example.com/ok")
        XCTAssertEqual(rejected.map(\.entry), ["https://notexample.com/x", "https://example.com.evil.net/y"])
        XCTAssertEqual(draft.entries, ["https://example.com/ok"])
    }

    func test_hostsAreValidatedAndListsAreKeptPerType() {
        var draft = SelectivePurgeDraft(zoneName: "example.com")
        draft.add("https://example.com/a")
        draft.target = .hosts
        XCTAssertTrue(draft.entries.isEmpty, "Hosts have their own list")
        let rejected = draft.add("WWW.example.com example.com https://example.com other.org")
        XCTAssertEqual(draft.entries, ["www.example.com", "example.com"])
        XCTAssertEqual(rejected, [.invalid("https://example.com"), .notInZone("other.org")])
        draft.target = .urls
        XCTAssertEqual(draft.entries, ["https://example.com/a"], "Switching back keeps the URLs")
    }

    func test_keepOnlyFailures_leavesTheFailedBatch() {
        var draft = SelectivePurgeDraft(zoneName: "example.com")
        let urls = (0..<101).map { "https://example.com/\($0)" }
        draft.add(urls.joined(separator: "\n"))
        let batch = CachePurgeBatchResult(chunks: [
            .init(chunkIndex: 0, urlCount: 100, purgeID: "p", failure: nil),
            .init(chunkIndex: 1, urlCount: 1, purgeID: nil, failure: .timeout)
        ])
        draft.keepOnlyFailures(of: batch, sent: draft.entries)
        XCTAssertEqual(draft.entries, Array(urls[100...]))
    }
}
