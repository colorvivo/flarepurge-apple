import Foundation

/// A `flarepurge://` link, parsed and validated.
///
/// Links come from outside the app (another app, a web page, the system), so
/// every parameter is checked before anything else looks at it, and a link
/// never purges by itself: the app always shows its confirmation first.
///
/// Routes the app handles itself:
/// - `flarepurge://zone?id=<zone>[&account=<account>]` opens a zone;
/// - `flarepurge://purge?zone=<zone>&everything=1[&account=…][&source=…]`
///   asks to purge a whole zone;
/// - `flarepurge://purge?url=<https://…>[&url=…][&zone=…][&account=…][&source=…]`
///   asks to purge URLs (the zone is found from the URL when not given).
///
/// Any other route is offered to the linked edition with its parameters
/// (`Edition.handle(url:)`); the free edition handles none.
public enum DeepLink: Equatable, Sendable {
    case zone(id: String, accountID: String?)
    case purge(PurgeLink)
    /// A route for the edition: its name and validated parameters.
    case edition(route: String, parameters: [String: String])

    public static let scheme = "flarepurge"
    /// Longest link accepted, in UTF-8 bytes.
    public static let maxLength = 8_192
    /// Longest URL accepted in a purge link.
    public static let maxURLLength = 2_048
    /// URLs accepted in one purge link.
    public static let maxURLs = 30
    /// Parameters accepted on an edition route.
    public static let maxParameters = 8
    /// Longest parameter value accepted on an edition route.
    public static let maxParameterLength = 512

    /// The link in `url`, or `nil` when it is not a valid `flarepurge://`
    /// link (wrong scheme, unknown shape, a parameter that fails its check).
    public static func parse(_ url: URL) -> DeepLink? {
        guard url.absoluteString.utf8.count <= maxLength,
              url.scheme?.lowercased() == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user == nil, components.password == nil, components.port == nil,
              let route = components.host?.lowercased(), isValidRoute(route),
              components.path.isEmpty || components.path == "/",
              components.fragment == nil
        else { return nil }
        let items = components.queryItems ?? []
        guard items.count <= maxURLs + 6 else { return nil }
        switch route {
        case "zone":
            guard let values = single(items, allowed: ["id", "account"]),
                  let id = values["id"], isValidZoneID(id) else { return nil }
            let account = values["account"]
            if let account, !isValidAccountID(account) { return nil }
            return .zone(id: id, accountID: account)
        case "purge":
            return PurgeLink(items: items).map(DeepLink.purge)
        default:
            guard items.count <= maxParameters else { return nil }
            var parameters: [String: String] = [:]
            for item in items {
                guard isValidParameterName(item.name), parameters[item.name] == nil,
                      let value = item.value, value.utf8.count <= maxParameterLength,
                      !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
                else { return nil }
                parameters[item.name] = value
            }
            return .edition(route: route, parameters: parameters)
        }
    }

    /// The link for this value, e.g. to put behind a widget or a shortcut.
    public var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .zone(let id, let accountID):
            components.host = "zone"
            components.queryItems = [URLQueryItem(name: "id", value: id)]
                + (accountID.map { [URLQueryItem(name: "account", value: $0)] } ?? [])
        case .purge(let link):
            components.host = "purge"
            components.queryItems = link.queryItems
        case .edition(let route, let parameters):
            components.host = route
            components.queryItems = parameters.keys.sorted().map { URLQueryItem(name: $0, value: parameters[$0]) }
            if components.queryItems?.isEmpty == true { components.queryItems = nil }
        }
        guard let url = components.url, Self.parse(url) == self else { return nil }
        return url
    }

    // MARK: - Checks

    /// A zone ID: letters and digits, at most 64 (Cloudflare's are 32
    /// hexadecimal digits).
    public static func isValidZoneID(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count) && value.unicodeScalars.allSatisfy(isASCIIAlphanumeric)
    }

    /// An app account ID: letters, digits and hyphens, at most 64 (a UUID).
    public static func isValidAccountID(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { isASCIIAlphanumeric($0) || $0 == "-" }
    }

    /// A route or a source: lowercase letters and hyphens, starting with a
    /// letter, at most 32.
    public static func isValidRoute(_ value: String) -> Bool {
        guard let first = value.unicodeScalars.first, ("a"..."z").contains(first),
              value.utf8.count <= 32 else { return false }
        return value.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || $0 == "-" }
    }

    static func isValidParameterName(_ value: String) -> Bool {
        (1...32).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) }
    }

    /// An `http` or `https` URL with a host, without user or password, at
    /// most `maxURLLength` long. Returns it normalized (scheme lowercased).
    public static func purgeableURL(_ text: String) -> URL? {
        guard text.utf8.count <= maxURLLength,
              !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0)
                  || CharacterSet.controlCharacters.contains($0) }),
              var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil
        else { return nil }
        components.scheme = scheme
        return components.url
    }

    private static func isASCIIAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }

    /// Each allowed name at most once, no other names, every value present.
    static func single(_ items: [URLQueryItem], allowed: Set<String>) -> [String: String]? {
        var values: [String: String] = [:]
        for item in items {
            guard allowed.contains(item.name), values[item.name] == nil, let value = item.value else { return nil }
            values[item.name] = value
        }
        return values
    }
}

/// What a `flarepurge://purge` link asks for. Nothing is purged until the
/// user confirms it in the app.
public struct PurgeLink: Equatable, Sendable {
    public enum Scope: Equatable, Sendable {
        case everything
        case urls([URL])
    }

    /// The zone, when the link names it. A URL purge without one is matched
    /// to a zone of the saved accounts from its host.
    public let zoneID: String?
    /// The app account (token) to use, when the link names it.
    public let accountID: String?
    public let scope: Scope
    /// Where the link came from, e.g. "link" (see `DeepLink.isValidRoute`),
    /// so the history can say it.
    public let source: String?

    public init?(zoneID: String?, accountID: String?, scope: Scope, source: String?) {
        if let zoneID, !DeepLink.isValidZoneID(zoneID) { return nil }
        if let accountID, !DeepLink.isValidAccountID(accountID) { return nil }
        if let source, !DeepLink.isValidRoute(source) { return nil }
        switch scope {
        case .everything:
            guard zoneID != nil else { return nil }
        case .urls(let urls):
            guard (1...DeepLink.maxURLs).contains(urls.count),
                  urls.allSatisfy({ DeepLink.purgeableURL($0.absoluteString) == $0 }) else { return nil }
        }
        self.zoneID = zoneID
        self.accountID = accountID
        self.scope = scope
        self.source = source
    }

    init?(items: [URLQueryItem]) {
        var zone: String?, account: String?, source: String?, everything = false
        var urls: [URL] = []
        for item in items {
            guard let value = item.value else { return nil }
            switch item.name {
            case "zone":
                guard zone == nil else { return nil }
                zone = value
            case "account":
                guard account == nil else { return nil }
                account = value
            case "source":
                guard source == nil else { return nil }
                source = value
            case "everything":
                guard value == "1", !everything else { return nil }
                everything = true
            case "url":
                guard let url = DeepLink.purgeableURL(value) else { return nil }
                if !urls.contains(url) { urls.append(url) }
            default:
                return nil
            }
        }
        if everything && !urls.isEmpty { return nil }
        if !everything && urls.isEmpty { return nil }
        self.init(zoneID: zone, accountID: account, scope: everything ? .everything : .urls(urls), source: source)
    }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if let zoneID { items.append(URLQueryItem(name: "zone", value: zoneID)) }
        if let accountID { items.append(URLQueryItem(name: "account", value: accountID)) }
        switch scope {
        case .everything: items.append(URLQueryItem(name: "everything", value: "1"))
        case .urls(let urls): items += urls.map { URLQueryItem(name: "url", value: $0.absoluteString) }
        }
        if let source { items.append(URLQueryItem(name: "source", value: source)) }
        return items
    }
}
