import Foundation

public protocol CacheServicing: Sendable {
    func purgeEverything(zoneID: String) async throws -> CachePurgeResult
    func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult
    func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult
}

public struct CacheService: CacheServicing {
    public static let maxURLsPerRequest = 30

    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func purgeEverything(zoneID: String) async throws -> CachePurgeResult {
        let body = CachePurgeRequest.everything
        return try await performPurge(zoneID: zoneID, body: body)
    }

    /// Purges a list of URLs, chunking at `maxURLsPerRequest`. Each chunk is
    /// attempted independently; a failure in one chunk no longer aborts the
    /// rest. The returned `CachePurgeBatchResult` reports the per-chunk
    /// outcome so the caller can surface partial success accurately.
    public func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult {
        guard !urls.isEmpty else {
            throw CloudflareAPIError.unknown("No URLs provided")
        }
        let chunks = urls.chunked(size: Self.maxURLsPerRequest)
        var outcomes: [CachePurgeBatchResult.ChunkOutcome] = []
        outcomes.reserveCapacity(chunks.count)
        for (idx, chunk) in chunks.enumerated() {
            do {
                let result = try await performPurge(zoneID: zoneID, body: CachePurgeRequest.files(chunk))
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: result.id, failure: nil))
            } catch let error as CloudflareAPIError {
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: nil, failure: error))
            } catch {
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: nil, failure: .unknown("")))
            }
        }
        return CachePurgeBatchResult(chunks: outcomes)
    }

    public func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult {
        guard !hosts.isEmpty else {
            throw CloudflareAPIError.unknown("No hosts provided")
        }
        let body = CachePurgeRequest.hosts(hosts)
        return try await performPurge(zoneID: zoneID, body: body)
    }

    private func performPurge(zoneID: String, body: CachePurgeRequest) async throws -> CachePurgeResult {
        let response: APIResponse<CachePurgeResult> = try await client.post(
            Endpoints.purgeCache(zoneID: zoneID),
            body: body
        )
        guard let result = response.result else {
            throw CloudflareAPIError.decoding("Missing purge result payload")
        }
        return result
    }
}

extension Array {
    func chunked(size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
