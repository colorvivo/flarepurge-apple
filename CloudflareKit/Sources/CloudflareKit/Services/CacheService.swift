import Foundation

public protocol CacheServicing: Sendable {
    func purgeEverything(zoneID: String) async throws -> CachePurgeResult
    func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult
    func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult
}

public struct CacheService: CacheServicing {
    /// Items per request (`PurgeLimits.maxItemsPerRequest`).
    public static let maxURLsPerRequest = PurgeLimits.maxItemsPerRequest

    /// How purges wait out Cloudflare's rate limit: the plan of a zone (for
    /// the default wait) and the visible wait itself. Without it a rate
    /// limit is retried silently by the client, as before.
    public struct RateLimitWaiting: Sendable {
        public let planName: @Sendable (_ zoneID: String) async -> String?
        public let wait: @Sendable (_ zoneID: String, _ seconds: TimeInterval) async throws -> Void

        public init(
            planName: @escaping @Sendable (_ zoneID: String) async -> String?,
            wait: @escaping @Sendable (_ zoneID: String, _ seconds: TimeInterval) async throws -> Void
        ) {
            self.planName = planName
            self.wait = wait
        }
    }

    private let client: APIClientProtocol
    private let waiting: RateLimitWaiting?

    public init(client: APIClientProtocol, waiting: RateLimitWaiting? = nil) {
        self.client = client
        self.waiting = waiting
    }

    public func purgeEverything(zoneID: String) async throws -> CachePurgeResult {
        let body = CachePurgeRequest.everything
        return try await performPurge(zoneID: zoneID, body: body)
    }

    /// Purges a list of URLs in requests of at most `maxURLsPerRequest`.
    /// A failure in one request doesn't stop the others, except when the
    /// rest would fail the same way: a rate limit still there after the
    /// allowed waits, or a wait the user cancelled (those requests are
    /// reported as failed without being sent, so they can be retried).
    /// The returned `CachePurgeBatchResult` reports each request.
    public func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult {
        guard !urls.isEmpty else {
            throw CloudflareAPIError.unknown("No URLs provided")
        }
        let chunks = PurgeLimits.batches(urls, size: Self.maxURLsPerRequest)
        var outcomes: [CachePurgeBatchResult.ChunkOutcome] = []
        outcomes.reserveCapacity(chunks.count)
        var stopWith: CloudflareAPIError?
        for (idx, chunk) in chunks.enumerated() {
            if let stopWith {
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: nil, failure: stopWith))
                continue
            }
            do {
                let result = try await performPurge(zoneID: zoneID, body: CachePurgeRequest.files(chunk))
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: result.id, failure: nil))
            } catch {
                let apiError = PurgeRateLimit.apiError(from: error)
                outcomes.append(.init(chunkIndex: idx, urlCount: chunk.count, purgeID: nil, failure: apiError))
                if waiting != nil, Self.stopsTheRest(apiError) { stopWith = apiError }
            }
        }
        return CachePurgeBatchResult(chunks: outcomes)
    }

    /// Purges hostnames, in requests of at most `maxURLsPerRequest`. Returns
    /// the first request's result; the first failure is thrown.
    public func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult {
        guard !hosts.isEmpty else {
            throw CloudflareAPIError.unknown("No hosts provided")
        }
        var first: CachePurgeResult?
        for chunk in PurgeLimits.batches(hosts, size: Self.maxURLsPerRequest) {
            let result = try await performPurge(zoneID: zoneID, body: CachePurgeRequest.hosts(chunk))
            if first == nil { first = result }
        }
        guard let first else { throw CloudflareAPIError.unknown("No hosts provided") }
        return first
    }

    static func stopsTheRest(_ error: CloudflareAPIError) -> Bool {
        if case .cancelled = error { return true }
        return PurgeRateLimit.rateLimitWait(for: error).isRateLimit
    }

    private func performPurge(zoneID: String, body: CachePurgeRequest) async throws -> CachePurgeResult {
        guard let waiting else {
            let response: APIResponse<CachePurgeResult> = try await client.post(
                Endpoints.purgeCache(zoneID: zoneID),
                body: body
            )
            guard let result = response.result else {
                throw CloudflareAPIError.decoding("Missing purge result payload")
            }
            return result
        }
        let json = try JSONEncoder().encode(body)
        let planName = await waiting.planName(zoneID)
        let data = try await PurgeRateLimit.perform(planName: planName, wait: { seconds in
            try await waiting.wait(zoneID, seconds)
        }, {
            // The rate limit comes back at once, so the wait is the
            // visible one above and not a silent retry in the client.
            try await client.postData(Endpoints.purgeCache(zoneID: zoneID), json: json, retryingRateLimits: false)
        })
        let response: APIResponse<CachePurgeResult>
        do {
            response = try JSONDecoder().decode(APIResponse<CachePurgeResult>.self, from: data)
        } catch {
            throw CloudflareAPIError.decoding(error.localizedDescription)
        }
        guard let result = response.result else {
            throw CloudflareAPIError.decoding("Missing purge result payload")
        }
        return result
    }
}
