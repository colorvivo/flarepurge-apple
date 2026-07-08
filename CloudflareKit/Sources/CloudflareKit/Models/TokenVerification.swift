import Foundation

public struct TokenVerification: Decodable, Sendable, Equatable {
    public let id: String
    public let status: String

    public var isActive: Bool { status == "active" }
}
