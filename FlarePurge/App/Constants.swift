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

    enum DeepLinks {
        static let scheme = "flarepurge"
        static func purgeURL(zoneID: String) -> URL {
            URL(string: "\(scheme)://purge/\(zoneID)")!
        }
    }

    enum ExternalLinks {
        static let cloudflareTokenTemplate = URL(string: "https://dash.cloudflare.com/profile/api-tokens")!
    }

    enum Storage {
        static let preferencesSuiteName = Constants.App.appGroupID
    }
}
