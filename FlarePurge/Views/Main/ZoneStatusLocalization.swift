import Foundation

/// Maps the raw Cloudflare status string (which the API returns in English
/// regardless of locale) to a localized label. Unknown statuses fall back
/// to a capitalized echo of the raw value.
enum ZoneStatusLabel {
    static func localized(_ raw: String) -> String {
        switch raw.lowercased() {
        case "active":
            return String(localized: "zone.status.active", defaultValue: "Active")
        case "pending":
            return String(localized: "zone.status.pending", defaultValue: "Pending")
        case "initializing":
            return String(localized: "zone.status.initializing", defaultValue: "Initializing")
        case "moved":
            return String(localized: "zone.status.moved", defaultValue: "Moved")
        case "deactivated":
            return String(localized: "zone.status.deactivated", defaultValue: "Deactivated")
        case "deleted":
            return String(localized: "zone.status.deleted", defaultValue: "Deleted")
        case "read only":
            return String(localized: "zone.status.readonly", defaultValue: "Read only")
        default:
            return raw.capitalized
        }
    }
}
