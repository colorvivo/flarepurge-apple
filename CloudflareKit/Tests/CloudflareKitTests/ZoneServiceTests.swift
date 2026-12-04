import XCTest
@testable import CloudflareKit

final class ZoneServiceTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func makeService() -> ZoneService {
        let session = MockURLProtocol.session()
        let client = APIClient(config: .init(
            session: session,
            rateLimiter: RateLimiter(config: .init(maxRetries: 0, baseDelay: 0, maxDelay: 0, jitterRange: 0...0)),
            tokenProvider: { "test_token" }
        ))
        return ZoneService(client: client)
    }

    func test_fetchAllZones_returnsZonesFromFixture() async throws {
        MockURLProtocol.handler = { _ in try .fixture("zones_page1") }
        let zones = try await makeService().fetchAllZones(accountID: nil)
        XCTAssertEqual(zones.count, 3)
        XCTAssertEqual(zones.first?.name, "meteo.es")
        XCTAssertTrue(zones.first?.isActive ?? false)
        XCTAssertEqual(zones.first?.accountID, "account_id_1")
    }

    func test_fetchZones_includesPaginationQuery() async throws {
        let captured = CapturedValue<URL?>()
        MockURLProtocol.handler = { request in
            captured.value = request.url
            return try .fixture("zones_page1")
        }
        _ = try await makeService().fetchZones(accountID: "account_id_1", page: 2, perPage: 25)
        let url = (captured.value ?? nil)?.absoluteString ?? ""
        XCTAssertTrue(url.contains("page=2"))
        XCTAssertTrue(url.contains("per_page=25"))
        XCTAssertTrue(url.contains("account.id=account_id_1"))
    }

    func test_fetchAllZones_throwsOnPaginationOverflow() async throws {
        // A handler that always declares `hasMorePages = true` (page 1 of 999)
        // would loop forever — the service must cap at maxPaginationDepth.
        let body = Data("""
        {
          "success": true,
          "errors": [],
          "messages": [],
          "result": [{"id":"z","name":"z","status":"active","name_servers":[],"account":{"id":"a","name":"A"}}],
          "result_info": {"page": 1, "per_page": 50, "total_pages": 999, "count": 1, "total_count": 49950}
        }
        """.utf8)
        MockURLProtocol.handler = { _ in .json(body) }
        do {
            _ = try await makeService().fetchAllZones(accountID: nil)
            XCTFail("Expected pagination overflow error")
        } catch let error as CloudflareAPIError {
            guard case .unknown = error else {
                XCTFail("Expected .unknown, got \(error)")
                return
            }
        }
    }

    func test_fetchAllZones_fetchesRemainingPagesInOrder() async throws {
        let pagesSeen = CapturedValue<[Int]>()
        pagesSeen.value = []
        let lock = NSLock()
        MockURLProtocol.handler = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            let page = Int(components?.queryItems?.first { $0.name == "page" }?.value ?? "1") ?? 1
            lock.lock(); pagesSeen.value?.append(page); lock.unlock()
            let body = """
            {"success":true,"errors":[],"messages":[],
             "result":[{"id":"z\(page)","name":"zone\(page).com","status":"active"}],
             "result_info":{"page":\(page),"per_page":50,"total_pages":7,"count":1,"total_count":7}}
            """
            return .json(Data(body.utf8))
        }
        let zones = try await makeService().fetchAllZones(accountID: nil)
        XCTAssertEqual(zones.map(\.id), (1...7).map { "z\($0)" })
        XCTAssertEqual(Set(pagesSeen.value ?? []), Set(1...7))
        XCTAssertEqual(pagesSeen.value?.count, 7)
    }
}
