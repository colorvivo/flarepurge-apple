import SwiftUI
import CloudflareKit

extension Zone {
    /// The zone's caching configuration page in the Cloudflare dashboard.
    /// With the zone's account ID the link goes straight to the page
    /// (`/<account>/<zone>/…`, the dashboard's own path); without it, the
    /// dashboard's documented placeholder form (`?to=/:account/:zone/…`,
    /// e.g. https://developers.cloudflare.com/cache/reference/development-mode/)
    /// asks the user to pick the account and zone.
    var cloudflareDashboardCachingURL: URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "dash.cloudflare.com"
        if let accountID, DeepLinkSafe.isIdentifier(accountID), DeepLinkSafe.isDomain(name) {
            components.path = "/\(accountID)/\(name)/caching/configuration"
        } else {
            components.path = "/"
            components.queryItems = [URLQueryItem(name: "to", value: "/:account/:zone/caching/configuration")]
        }
        return components.url
    }
}

/// Checks for the values put in a dashboard path.
private enum DeepLinkSafe {
    static func isIdentifier(_ value: String) -> Bool {
        (1...64).contains(value.count) && value.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
        }
    }

    static func isDomain(_ value: String) -> Bool {
        (1...253).contains(value.count) && value.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "-"
        }
    }
}

/// "Open in Cloudflare": the zone's caching page in the dashboard, for
/// what FlarePurge doesn't change (cache rules, TTLs, Development Mode).
struct OpenInCloudflareLink: View {
    let zone: Zone

    var body: some View {
        if let url = zone.cloudflareDashboardCachingURL {
            Link(destination: url) {
                Label {
                    Text("zoneDetail.openInCloudflare", bundle: .main)
                } icon: {
                    Image(systemName: "arrow.up.right.square")
                }
                .frame(minHeight: 44)
            }
            .foregroundStyle(FPColor.accentText)
            .accessibilityHint(Text("mac.accounts.addHint", bundle: .main))
            .help(Text("mac.accounts.addHint", bundle: .main))
        }
    }
}
