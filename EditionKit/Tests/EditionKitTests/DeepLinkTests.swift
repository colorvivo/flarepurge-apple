import XCTest
@testable import EditionKit

final class DeepLinkTests: XCTestCase {
    private func parse(_ text: String) -> DeepLink? {
        URL(string: text).flatMap(DeepLink.parse)
    }

    func testZoneLinks() {
        XCTAssertEqual(parse("flarepurge://zone?id=023e105f4ecef8ad9ca31a8372d0c353"),
                       .zone(id: "023e105f4ecef8ad9ca31a8372d0c353", accountID: nil))
        XCTAssertEqual(parse("FlarePurge://ZONE?id=cv01colorvivocom&account=3F2504E0-4F89-11D3-9A0C-0305E82C3301"),
                       .zone(id: "cv01colorvivocom", accountID: "3F2504E0-4F89-11D3-9A0C-0305E82C3301"))
    }

    func testPurgeLinks() {
        let everything = parse("flarepurge://purge?zone=abc123&everything=1&source=widget")
        XCTAssertEqual(everything, .purge(PurgeLink(zoneID: "abc123", accountID: nil, scope: .everything, source: "widget")!))
        let urls = parse("flarepurge://purge?url=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1%26c%3D2&url=HTTP://example.com/b")
        guard case .purge(let link)? = urls, case .urls(let list) = link.scope else { return XCTFail("\(String(describing: urls))") }
        XCTAssertEqual(list.map(\.absoluteString), ["https://example.com/a?b=1&c=2", "http://example.com/b"])
        XCTAssertNil(link.zoneID)
    }

    func testEditionRoutesKeepTheirParameters() {
        XCTAssertEqual(parse("flarepurge://template?id=6F9619FF-8B86-D011-B42D-00C04FC964FF&source=shortcut"),
                       .edition(route: "template", parameters: ["id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "source": "shortcut"]))
        XCTAssertEqual(parse("flarepurge://health"), .edition(route: "health", parameters: [:]))
    }

    func testMaliciousAndMalformedLinksAreRejected() {
        let rejected = [
            "https://zone?id=abc",                                   // wrong scheme
            "flarepurge://zone",                                     // no id
            "flarepurge://zone?id=../../etc",                        // not alphanumeric
            "flarepurge://zone?id=abc&id=def",                       // repeated
            "flarepurge://zone?id=abc&extra=1",                      // unknown parameter
            "flarepurge://zone?id=\(String(repeating: "a", count: 65))",
            "flarepurge://zone/path?id=abc",                         // path
            "flarepurge://user:pw@zone?id=abc",                      // credentials
            "flarepurge://zone:8080?id=abc",                         // port
            "flarepurge://zone?id=abc#frag",
            "flarepurge://purge?zone=abc",                           // nothing to purge
            "flarepurge://purge?url=https://example.com&everything=1",
            "flarepurge://purge?everything=1",                       // everything without zone
            "flarepurge://purge?everything=yes&zone=abc",
            "flarepurge://purge?url=javascript:alert(1)",
            "flarepurge://purge?url=file:///etc/passwd",
            "flarepurge://purge?url=ftp://example.com/x",
            "flarepurge://purge?url=https://user:pw@example.com/",
            "flarepurge://purge?url=https%3A%2F%2Fexample.com%2Fa%20b",
            "flarepurge://purge?url=https:///nohost",
            "flarepurge://purge?url=https://example.com&source=Widget!",
            "flarepurge://purge?url=https://example.com&account=a%2Fb",
            "flarepurge://purge?url=https://example.com/\(String(repeating: "a", count: 2_100))",
            "flarepurge://Bad_Route",
            "flarepurge://template?id=\(String(repeating: "x", count: 600))",
            "flarepurge://template?a=1&a=2",
            "flarepurge://template?bad-name=1",
            "flarepurge://template?id=%0Aevil",
            "flarepurge://t?a=1&b=2&c=3&d=4&e=5&f=6&g=7&h=8&i=9"
        ]
        for text in rejected {
            XCTAssertNil(parse(text), text)
        }
        let tooMany = (0...DeepLink.maxURLs).map { "url=https://example.com/\($0)" }.joined(separator: "&")
        XCTAssertNil(parse("flarepurge://purge?\(tooMany)"))
        let huge = "flarepurge://template?id=" + String(repeating: "a", count: DeepLink.maxLength)
        XCTAssertNil(parse(huge))
    }

    func testLinksRoundTrip() throws {
        let values: [DeepLink] = [
            .zone(id: "abc123", accountID: "acc-1"),
            .purge(try XCTUnwrap(PurgeLink(zoneID: "abc123", accountID: "acc-1", scope: .everything, source: "widget"))),
            .purge(try XCTUnwrap(PurgeLink(zoneID: nil, accountID: nil,
                                           scope: .urls([URL(string: "https://example.com/a?b=1&c=2+3")!]), source: "share"))),
            .edition(route: "template", parameters: ["id": "x y&z=1"])
        ]
        for value in values {
            let url = try XCTUnwrap(value.url, "\(value)")
            XCTAssertEqual(DeepLink.parse(url), value)
        }
    }

    func testInboxKeepsEntriesUntilDrained() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let inbox = HistoryInbox(container: dir)
        XCTAssertTrue(inbox.drain().isEmpty)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try inbox.append(HistoryEntry(zoneID: "z1", accountID: "a1", summary: "URLs · 1", systemImage: "link",
                                      failure: nil, source: "Share", date: date, zoneName: "example.com"))
        try inbox.append(HistoryEntry(zoneID: "z2", accountID: nil, summary: "Everything", systemImage: "flame", failure: "No"))
        let drained = inbox.drain()
        XCTAssertEqual(drained.map(\.zoneID), ["z1", "z2"])
        XCTAssertEqual(drained.first?.date, date)
        XCTAssertEqual(drained.first?.source, "Share")
        XCTAssertTrue(inbox.drain().isEmpty)
        for i in 0..<(HistoryInbox.maxEntries + 5) {
            try inbox.append(HistoryEntry(zoneID: "z\(i)", accountID: nil, summary: "", systemImage: "", failure: nil))
        }
        let capped = inbox.drain()
        XCTAssertEqual(capped.count, HistoryInbox.maxEntries)
        XCTAssertEqual(capped.first?.zoneID, "z5")
    }
}
