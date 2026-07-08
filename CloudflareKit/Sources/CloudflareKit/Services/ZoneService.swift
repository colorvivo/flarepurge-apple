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

    public func fetchAllZones(accountID: String?) async throws -> [Zone] {
        var collected: [Zone] = []
        var page = 1
        let perPage = 50
        while true {
            let (zones, info) = try await fetchZones(accountID: accountID, page: page, perPage: perPage)
            collected.append(contentsOf: zones)
            guard let info, info.hasMorePages else { break }
            page += 1
            if page > Self.maxPaginationDepth {
                throw CloudflareAPIError.unknown(
                    "Zone pagination exceeded \(Self.maxPaginationDepth) pages; refine the filter or report this."
                )
            }
        }
        return collected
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
