import Foundation

public enum Endpoints {
    public static let base = URL(string: "https://api.cloudflare.com/client/v4")!

    public static func url(_ path: String, queryItems: [URLQueryItem] = []) -> URL {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        return components.url!
    }

    public static let verifyToken = "/user/tokens/verify"
    public static let accounts = "/accounts"
    public static let zones = "/zones"

    public static func purgeCache(zoneID: String) -> String {
        "/zones/\(zoneID)/purge_cache"
    }
}
