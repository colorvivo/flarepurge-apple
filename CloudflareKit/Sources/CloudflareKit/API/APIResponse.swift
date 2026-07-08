import Foundation

public struct APIResponse<T: Decodable & Sendable>: Decodable, Sendable {
    public let success: Bool
    public let errors: [APIError]
    public let messages: [APIMessage]
    public let result: T?
    public let resultInfo: ResultInfo?

    enum CodingKeys: String, CodingKey {
        case success, errors, messages, result
        case resultInfo = "result_info"
    }
}

public struct APIError: Decodable, Sendable, Equatable {
    public let code: Int
    public let message: String
    public let errorChain: [APIError]?

    enum CodingKeys: String, CodingKey {
        case code, message
        case errorChain = "error_chain"
    }
}

public struct APIMessage: Decodable, Sendable, Equatable {
    public let code: Int?
    public let message: String
}

public struct ResultInfo: Decodable, Sendable, Equatable {
    public let page: Int?
    public let perPage: Int?
    public let totalPages: Int?
    public let count: Int?
    public let totalCount: Int?

    enum CodingKeys: String, CodingKey {
        case page, count
        case perPage = "per_page"
        case totalPages = "total_pages"
        case totalCount = "total_count"
    }

    public var hasMorePages: Bool {
        guard let page, let totalPages else { return false }
        return page < totalPages
    }
}
