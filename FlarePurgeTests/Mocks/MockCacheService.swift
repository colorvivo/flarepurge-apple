import Foundation
import CloudflareKit

final class MockCacheService: CacheServicing, @unchecked Sendable {
    var purgeEverythingHandler: @Sendable (String) async throws -> CachePurgeResult = { _ in
        CachePurgeResult(id: "mock_purge")
    }
    var purgeURLsHandler: @Sendable (String, [String]) async throws -> CachePurgeBatchResult = { _, _ in
        CachePurgeBatchResult(chunks: [])
    }
    var purgeHostsHandler: @Sendable (String, [String]) async throws -> CachePurgeResult = { _, _ in
        CachePurgeResult(id: "mock_purge")
    }

    func purgeEverything(zoneID: String) async throws -> CachePurgeResult {
        try await purgeEverythingHandler(zoneID)
    }

    func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult {
        try await purgeURLsHandler(zoneID, urls)
    }

    func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult {
        try await purgeHostsHandler(zoneID, hosts)
    }
}
