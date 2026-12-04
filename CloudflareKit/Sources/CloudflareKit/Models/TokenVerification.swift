import Foundation

public struct TokenVerification: Decodable, Sendable, Equatable {
    public let id: String
    public let status: String
    /// When the token stops working, if it was created with an expiry
    /// (`expires_on` in `/user/tokens/verify`). `nil` for tokens without one.
    public let expiresOn: Date?

    public var isActive: Bool { status == "active" }

    enum CodingKeys: String, CodingKey {
        case id, status
        case expiresOn = "expires_on"
    }

    public init(id: String, status: String, expiresOn: Date? = nil) {
        self.id = id
        self.status = status
        self.expiresOn = expiresOn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        status = try container.decode(String.self, forKey: .status)
        // Lenient: an unexpected format must not break token validation.
        if let raw = try? container.decodeIfPresent(String.self, forKey: .expiresOn) {
            expiresOn = Self.parse(raw)
        } else {
            expiresOn = nil
        }
    }

    /// Days left before `expiresOn` (rounded down), or `nil` without an expiry.
    public func daysUntilExpiry(from now: Date = Date()) -> Int? {
        guard let expiresOn else { return nil }
        return Int(floor(expiresOn.timeIntervalSince(now) / 86_400))
    }

    private static func parse(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}
