import Foundation

public protocol ZoneServicing: Sendable {
    func fetchAllZones(accountID: String?) async throws -> [Zone]
    func fetchZones(accountID: String?, page: Int, perPage: Int) async throws -> (zones: [Zone], info: ResultInfo?)
}

public struct ZoneService: ZoneServicing {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public static let maxPaginationDepth = 200
    /// Pages fetched at once after the first one. Small on purpose: the zone
    /// list is not worth eating into the 1200 requests / 5 min budget.
    public static let maxConcurrentPages = 4
    static let perPage = 50

    /// Every zone the token can see. The first page says how many pages there
    /// are; the rest are fetched in parallel (at most `maxConcurrentPages` at a
    /// time) and reassembled in page order. With 500 zones that is 1 + 9
    /// requests in ~3 round trips instead of 10 in a row (UX audit 2026-12, P-1).
    public func fetchAllZones(accountID: String?) async throws -> [Zone] {
        let (first, info) = try await fetchZones(accountID: accountID, page: 1, perPage: Self.perPage)
        guard let info, info.hasMorePages, let totalPages = info.totalPages else { return first }
        if totalPages > Self.maxPaginationDepth {
            throw CloudflareAPIError.unknown(
                "Zone pagination exceeded \(Self.maxPaginationDepth) pages; refine the filter or report this."
            )
        }

        var pages: [Int: [Zone]] = [1: first]
        try await withThrowingTaskGroup(of: (Int, [Zone]).self) { group in
            var next = 2
            func addNext() {
                let page = next
                next += 1
                group.addTask {
                    let (zones, _) = try await fetchZones(accountID: accountID, page: page, perPage: Self.perPage)
                    return (page, zones)
                }
            }
            while next <= totalPages, next - 2 < Self.maxConcurrentPages { addNext() }
            while let (page, zones) = try await group.next() {
                pages[page] = zones
                if next <= totalPages { addNext() }
            }
        }
        return (1...totalPages).flatMap { pages[$0] ?? [] }
    }

    public func fetchZones(accountID: String?, page: Int, perPage: Int) async throws -> (zones: [Zone], info: ResultInfo?) {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(perPage)),
            URLQueryItem(name: "order", value: "name"),
            URLQueryItem(name: "direction", value: "asc"),
            URLQueryItem(name: "status", value: "active")
        ]
        if let accountID {
            query.append(URLQueryItem(name: "account.id", value: accountID))
        }
        let response: APIResponse<[Zone]> = try await client.get(Endpoints.zones, queryItems: query)
        return (response.result ?? [], response.resultInfo)
    }
}
