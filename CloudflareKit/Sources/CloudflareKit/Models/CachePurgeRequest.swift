import Foundation

public struct CachePurgeRequest: Encodable, Sendable {
    public var purgeEverything: Bool?
    public var files: [String]?
    public var hosts: [String]?
    public var tags: [String]?
    public var prefixes: [String]?

    enum CodingKeys: String, CodingKey {
        case purgeEverything = "purge_everything"
        case files, hosts, tags, prefixes
    }

    private init(
        purgeEverything: Bool? = nil,
        files: [String]? = nil,
        hosts: [String]? = nil,
        tags: [String]? = nil,
        prefixes: [String]? = nil
    ) {
        self.purgeEverything = purgeEverything
        self.files = files
        self.hosts = hosts
        self.tags = tags
        self.prefixes = prefixes
    }

    public static let everything = CachePurgeRequest(purgeEverything: true)

    public static func files(_ urls: [String]) -> CachePurgeRequest {
        CachePurgeRequest(files: urls)
    }

    public static func hosts(_ hosts: [String]) -> CachePurgeRequest {
        CachePurgeRequest(hosts: hosts)
    }
}

public struct CachePurgeResult: Decodable, Sendable, Equatable {
    public let id: String

    public init(id: String) {
        self.id = id
    }
}

/// Outcome of a `purgeURLs` call, which may fan out into multiple chunked
/// requests when the caller passes more URLs than Cloudflare accepts per
/// request (30). Each chunk is attempted independently; callers can inspect
/// `successCount` / `failureCount` to decide whether to treat the operation
/// as fully successful, partially successful, or failed.
public struct CachePurgeBatchResult: Sendable, Equatable {
    public struct ChunkOutcome: Sendable, Equatable {
        public let chunkIndex: Int
        public let urlCount: Int
        public let purgeID: String?
        public let failure: CloudflareAPIError?

        public var isSuccess: Bool { failure == nil }

        public init(chunkIndex: Int, urlCount: Int, purgeID: String?, failure: CloudflareAPIError?) {
            self.chunkIndex = chunkIndex
            self.urlCount = urlCount
            self.purgeID = purgeID
            self.failure = failure
        }
    }

    public let chunks: [ChunkOutcome]

    public init(chunks: [ChunkOutcome]) {
        self.chunks = chunks
    }

    public var successCount: Int { chunks.filter(\.isSuccess).count }
    public var failureCount: Int { chunks.count - successCount }
    public var isFullSuccess: Bool { !chunks.isEmpty && failureCount == 0 }
    public var firstPurgeID: String? { chunks.first(where: \.isSuccess)?.purgeID }
    public var firstFailure: CloudflareAPIError? { chunks.first(where: { !$0.isSuccess })?.failure }
}
