import Foundation

public struct TokenValidationResult: Sendable, Equatable {
    public let verification: TokenVerification
    public let accounts: [Account]

    public init(verification: TokenVerification, accounts: [Account]) {
        self.verification = verification
        self.accounts = accounts
    }
}

public protocol AuthServicing: Sendable {
    func verify() async throws -> TokenVerification
    func listAccounts() async throws -> [Account]
    func validateAndFetchAccounts() async throws -> TokenValidationResult
}

public struct AuthService: AuthServicing {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    public func verify() async throws -> TokenVerification {
        let response: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
        guard let result = response.result else {
            throw CloudflareAPIError.decoding("Missing token verification payload")
        }
        return result
    }

    public func listAccounts() async throws -> [Account] {
        let response: APIResponse<[Account]> = try await client.get(Endpoints.accounts, queryItems: [
            URLQueryItem(name: "per_page", value: "50")
        ])
        return response.result ?? []
    }

    public func validateAndFetchAccounts() async throws -> TokenValidationResult {
        let verification = try await verify()
        let accounts = try await listAccounts()
        return TokenValidationResult(verification: verification, accounts: accounts)
    }

    public static func deriveAccounts(fromZones zones: [Zone]) -> [Account] {
        var seen: [String: Account] = [:]
        for zone in zones {
            guard let accountID = zone.accountID, seen[accountID] == nil else { continue }
            let name = zone.accountName ?? accountID
            seen[accountID] = Account(id: accountID, name: name, type: nil)
        }
        return Array(seen.values).sorted(by: { $0.name < $1.name })
    }
}
