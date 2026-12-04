import XCTest
@testable import CloudflareKit

final class ZoneLookupTests: XCTestCase {
    private let zones = [
        Zone(id: "1", name: "example.com", status: "active", accountName: "Agency"),
        Zone(id: "2", name: "shop.example.com", status: "active", accountName: "Client"),
        Zone(id: "3", name: "xn--bcher-kva.example", status: "active"),
        Zone(id: "4", name: "münchen.example", status: "active"),
        Zone(id: "5", name: "other.org", status: "active"),
    ]

    private func match(_ text: String) -> String? {
        ZoneLookup.zone(for: text, in: zones)?.id
    }

    func testHostAndParentsLongestMatchWins() {
        XCTAssertEqual(match("https://www.example.com/path/page.html"), "1")
        XCTAssertEqual(match("https://example.com"), "1")
        XCTAssertEqual(match("https://cdn.shop.example.com/a.css"), "2", "The closest parent wins")
        XCTAssertEqual(match("https://shop.example.com/"), "2")
        XCTAssertNil(match("https://notexample.com/"), "A suffix that isn't a parent domain doesn't match")
        XCTAssertNil(match("https://example.com.evil.net/"))
    }

    func testCasePortsTrailingDotsUserInfoQueryAndFragment() {
        XCTAssertEqual(match("HTTPS://WWW.Example.COM:8443/x?y=1#z"), "1")
        XCTAssertEqual(match("https://www.example.com./"), "1")
        XCTAssertEqual(match("https://user:pw@www.example.com/"), "1")
        XCTAssertEqual(match("www.example.com/path"), "1", "No scheme")
        XCTAssertEqual(match("  <https://www.example.com/a>  "), "1")
        XCTAssertEqual(match("//www.example.com/a"), "1")
        XCTAssertNil(match("https://www.example.com:abc/"), "Not a port")
    }

    func testIDNsMatchInEitherForm() {
        XCTAssertEqual(match("https://bücher.example/katalog"), "3", "Unicode URL, punycode zone")
        XCTAssertEqual(match("https://www.BÜCHER.example/"), "3")
        XCTAssertEqual(match("https://xn--mnchen-3ya.example/"), "4", "Punycode URL, Unicode zone")
        XCTAssertEqual(match("https://münchen。example/"), "4", "Ideographic full stop")
        XCTAssertEqual(ZoneLookup.normalizedDomain("例え.テスト"), "xn--r8jz45g.xn--zckzah")
        XCTAssertEqual(ZoneLookup.normalizedDomain("München.Example."), "xn--mnchen-3ya.example")
    }

    func testThingsThatAreNotDomains() {
        XCTAssertNil(ZoneLookup.host(in: "example"))
        XCTAssertNil(ZoneLookup.host(in: ""))
        XCTAssertNil(ZoneLookup.host(in: "two words.com"))
        XCTAssertNil(ZoneLookup.host(in: "https://192.168.1.10/"))
        XCTAssertNil(ZoneLookup.host(in: "https://[2001:db8::1]/"))
        XCTAssertNil(ZoneLookup.host(in: "https://exa mple.com"))
        XCTAssertNil(ZoneLookup.host(in: "https://a..com"))
        XCTAssertEqual(ZoneLookup.host(in: "https://www.example.com"), "www.example.com")
    }

    func testFirstOfTwoEqualNamesWins() {
        let twice = [Zone(id: "a", name: "example.com", status: "active"),
                     Zone(id: "b", name: "example.com", status: "active")]
        XCTAssertEqual(ZoneLookup.zone(for: "https://example.com/", in: twice)?.id, "a")
    }
}
