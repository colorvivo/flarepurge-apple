import Foundation

/// A Cloudflare API token permission an edition needs in addition to the
/// app's own.
public struct TokenPermission: Hashable, Sendable, Identifiable {
    /// Short name as the permission card shows it, e.g. "Zone · Read".
    /// Cloudflare's names are not localized.
    public let name: String
    /// Path in Cloudflare's token editor, e.g. "Zone → Zone → Read".
    public let scopePath: String
    /// Why it is needed, already localized.
    public let purpose: String

    public var id: String { scopePath }

    public init(name: String, scopePath: String, purpose: String) {
        self.name = name
        self.scopePath = scopePath
        self.purpose = purpose
    }
}
