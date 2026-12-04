import Foundation

/// A place in the app's UI where an edition may add views.
///
/// Only places the app actually hosts are listed. A new slot is added here
/// together with the code in the app that shows its contributions.
public enum Slot: String, Sendable, CaseIterable {
    /// Extra sections in Settings (macOS Settings › General, iOS Settings).
    case settingsSections
    /// Extra sections in the macOS menu bar extra, between the favorites and
    /// the last purge.
    case menuBarSections
    /// Extra ways to purge one zone, in the zone's detail, after the app's
    /// own purge actions. The context carries the zone. A contribution with
    /// a `launcher` shows as one more action card that opens its view in a
    /// sheet; one without a launcher is shown inline.
    case purgeModes
    /// Read-only information about one zone, in the zone's detail, below its
    /// purge actions. The context carries the zone. Contributions are shown
    /// like `purgeModes`: a launcher card that opens a sheet, or inline.
    case zoneInsights
    /// Whole screens of the edition in the app's navigation: a row in the
    /// sidebar (iPad, Mac) and a tab on iPhone. Only contributions with a
    /// `launcher` are shown; its title and image label the entry.
    case appDestinations
}

/// What the app tells the edition about the place where a slot is shown.
public struct SlotContext: Equatable, Sendable {
    /// The zone on screen, for slots that belong to one zone.
    public let zone: ZoneReference?

    public init(zone: ZoneReference? = nil) {
        self.zone = zone
    }

    /// No particular context (app-wide slots).
    public static let none = SlotContext()
}

/// A Cloudflare zone as the app shows it, without the app's model types.
public struct ZoneReference: Equatable, Hashable, Sendable {
    /// Cloudflare zone ID.
    public let id: String
    /// Zone name (the apex domain, e.g. "example.com").
    public let name: String
    /// ID of the app account (token) the zone was listed with. Pass it to
    /// `HostContext` calls so they use that account's token.
    public let accountID: String?
    /// Cloudflare plan name as the API reports it ("Free Website", "Pro
    /// Plan"…), when known.
    public let planName: String?
    /// When Development Mode turns itself off, if it is on (as the zone
    /// list last reported it).
    public let developmentModeEndsAt: Date?

    public init(id: String, name: String, accountID: String?, planName: String?, developmentModeEndsAt: Date? = nil) {
        self.id = id
        self.name = name
        self.accountID = accountID
        self.planName = planName
        self.developmentModeEndsAt = developmentModeEndsAt
    }
}
