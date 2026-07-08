import Foundation

public struct Zone: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let status: String
    public let nameServers: [String]?
    public let accountID: String?
    public let accountName: String?
    /// Cloudflare plan name ("Free", "Pro", "Business", "Enterprise"). Nil for
    /// cached zones decoded before this field was added — treat as optional.
    public let planName: String?
    /// Date the zone was added to Cloudflare, parsed from `created_on` (ISO8601).
    /// Nil for legacy cache entries decoded before this field was added.
    public let createdOn: Date?

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case nameServers = "name_servers"
        case account
        case plan
        case createdOn = "created_on"
    }

    enum AccountKeys: String, CodingKey {
        case id, name
    }

    enum PlanKeys: String, CodingKey {
        case name
    }

    public init(
        id: String,
        name: String,
        status: String,
        nameServers: [String]? = nil,
        accountID: String? = nil,
        accountName: String? = nil,
        planName: String? = nil,
        createdOn: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.nameServers = nameServers
        self.accountID = accountID
        self.accountName = accountName
        self.planName = planName
        self.createdOn = createdOn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.status = try container.decode(String.self, forKey: .status)
        self.nameServers = try container.decodeIfPresent([String].self, forKey: .nameServers)
        if let accountContainer = try? container.nestedContainer(keyedBy: AccountKeys.self, forKey: .account) {
            self.accountID = try accountContainer.decodeIfPresent(String.self, forKey: .id)
            self.accountName = try accountContainer.decodeIfPresent(String.self, forKey: .name)
        } else {
            self.accountID = nil
            self.accountName = nil
        }
        if let planContainer = try? container.nestedContainer(keyedBy: PlanKeys.self, forKey: .plan) {
            self.planName = try planContainer.decodeIfPresent(String.self, forKey: .name)
        } else {
            self.planName = nil
        }
        // Cloudflare returns ISO8601 with fractional seconds. Try both parsers
        // to be lenient; fall back to nil rather than failing the whole decode.
        if let raw = try container.decodeIfPresent(String.self, forKey: .createdOn) {
            self.createdOn = Self.parseISODate(raw)
        } else {
            self.createdOn = nil
        }
    }

    /// Mirrors the Cloudflare API shape when encoding so a decoded Zone
    /// can be round-tripped through JSON (used by FlarePurge's on-disk
    /// zones cache). Only writes the nested `account` / `plan` dict when
    /// at least one of their fields is present.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(nameServers, forKey: .nameServers)
        if accountID != nil || accountName != nil {
            var accountContainer = container.nestedContainer(keyedBy: AccountKeys.self, forKey: .account)
            try accountContainer.encodeIfPresent(accountID, forKey: .id)
            try accountContainer.encodeIfPresent(accountName, forKey: .name)
        }
        if let planName {
            var planContainer = container.nestedContainer(keyedBy: PlanKeys.self, forKey: .plan)
            try planContainer.encode(planName, forKey: .name)
        }
        if let createdOn {
            try container.encode(Self.isoFormatter.string(from: createdOn), forKey: .createdOn)
        }
    }

    public var isActive: Bool { status == "active" }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFormatterNoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseISODate(_ raw: String) -> Date? {
        isoFormatter.date(from: raw) ?? isoFormatterNoFraction.date(from: raw)
    }
}
