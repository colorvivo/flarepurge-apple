import Foundation

public struct Account: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let type: String?

    public init(id: String, name: String, type: String? = nil) {
        self.id = id
        self.name = name
        self.type = type
    }
}
