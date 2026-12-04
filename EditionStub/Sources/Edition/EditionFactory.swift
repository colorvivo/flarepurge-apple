import Foundation
import EditionKit

/// Entry point of the linked edition. The app calls `make()` once.
public enum EditionFactory {
    @MainActor
    public static func make() -> any EditionKit.Edition {
        FreeEdition()
    }
}

/// The free edition: everything the app does is free, and it adds nothing.
@MainActor
public final class FreeEdition: EditionKit.Edition {
    public init() {}

    public var kind: EditionKind { .free }
    public var entitlement: Entitlement { .notApplicable }

    public func start(host: any HostContext) {}

    public func contributions(for slot: Slot, context: SlotContext) -> [Contribution] { [] }

    public func extraTokenPermissions() -> [TokenPermission] { [] }

    public func aboutPriceLabel() -> String {
        // The key lives in the app's catalog (main bundle).
        String(localized: "mac.about.spec.price.value",
               defaultValue: "$0.00 · no IAP · no account",
               bundle: .main)
    }

    public func handle(url: URL) -> Bool { false }

    public func purgeSourceLabel(_ source: String) -> String? { nil }
}
