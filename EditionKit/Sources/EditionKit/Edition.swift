import Foundation

/// What the app links as its edition.
///
/// The app imports the module `Edition` and calls `EditionFactory.make()`
/// exactly once (in `AppState`). Which package provides that module is
/// decided by the project spec, not by the code:
///
/// - this repository links `EditionStub`, the free edition, which returns
///   `.free`, `.notApplicable` and no contributions;
/// - another build may link a different package with the same module name.
///
/// The protocol lists *extension points* (slots, token permissions, the price
/// line in About), never features. Adding something to an edition must not
/// require changes here; changing this protocol requires the stub to keep
/// compiling.
@MainActor
public protocol Edition: AnyObject {
    /// Which edition this is.
    var kind: EditionKind { get }

    /// The current entitlement. The free edition always reports
    /// `.notApplicable`. Implementations that change it over time should be
    /// `@Observable` so SwiftUI views refresh.
    var entitlement: Entitlement { get }

    /// Called once at launch, after the app state is ready.
    func start(host: any HostContext)

    /// Views to insert in a slot of the app's UI, in order. Empty when the
    /// edition has nothing to add there. `context` says where the slot is
    /// shown (for example, which zone).
    func contributions(for slot: Slot, context: SlotContext) -> [Contribution]

    /// Token permissions this edition needs on top of the app's own
    /// (Zone Read, Cache Purge). The token wizard lists them.
    func extraTokenPermissions() -> [TokenPermission]

    /// The value of the "Price" line in the About window, already localized.
    func aboutPriceLabel() -> String

    /// Gives the edition a chance to handle a URL opened in the app. Returns
    /// `true` when it did. The app parses `flarepurge://` links first
    /// (`DeepLink`) and only offers the edition valid links whose route it
    /// does not handle itself.
    func handle(url: URL) -> Bool

    /// A short, localized name for a purge `source` of a link (see
    /// `PurgeLink.source`) that the edition knows, for the history. `nil`
    /// for sources it doesn't know.
    func purgeSourceLabel(_ source: String) -> String?
}

extension Edition {
    /// Contributions to an app-wide slot (no context).
    public func contributions(for slot: Slot) -> [Contribution] {
        contributions(for: slot, context: .none)
    }
}

/// Which edition is linked.
public enum EditionKind: String, Sendable, CaseIterable {
    case free
    case pro
}
