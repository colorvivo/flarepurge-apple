import Foundation

enum Constants {
    enum App {
        static let bundleID = "com.colorvivo.flarepurge"

        // App Group ID — in macOS App Store sandbox, the entitlement must carry the
        // Team ID prefix so the suite is recognized as the app's own container.
        // Without the prefix the sandbox treats UserDefaults(suiteName:) as foreign
        // data access and throws the "wants to access data from other apps" TCC
        // prompt on every launch. iOS accepts the bare form and existing installs
        // persist their defaults under it, so we keep iOS unchanged.
        #if os(macOS)
        static let appGroupID = "99443VK46V.group.com.colorvivo.flarepurge"
        #else
        static let appGroupID = "group.com.colorvivo.flarepurge"
        #endif

        static let keychainService = "com.colorvivo.flarepurge.tokens"
        static let keychainAccessGroup: String? = nil
    }

    enum ExternalLinks {
        /// Cloudflare's user-token template with the two permissions the app
        /// needs (Zone Read and Cache Purge) on all zones, pre-selected. Only
        /// pre-fills the form; the user still creates the token there.
        /// https://developers.cloudflare.com/fundamentals/api/how-to/account-owned-token-template/
        /// (`/user/tokens/verify` and `/accounts` need no permission.)
        static let cloudflareTokenTemplate = URL(string: "https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%2C%7B%22key%22%3A%22cache%22%2C%22type%22%3A%22purge%22%7D%5D&accountId=%2A&zoneId=all&name=FlarePurge")!
    }

    enum Storage {
        static let preferencesSuiteName = Constants.App.appGroupID
    }
}
