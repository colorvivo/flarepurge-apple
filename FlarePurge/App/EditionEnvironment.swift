import SwiftUI
import EditionKit

/// Token permissions the linked edition needs on top of the app's own
/// (`Edition.extraTokenPermissions()`). Set at the root of the token wizard
/// and of the iOS add-key screen; empty in the free edition.
private struct ExtraTokenPermissionsKey: EnvironmentKey {
    static let defaultValue: [TokenPermission] = []
}

extension EnvironmentValues {
    var extraTokenPermissions: [TokenPermission] {
        get { self[ExtraTokenPermissionsKey.self] }
        set { self[ExtraTokenPermissionsKey.self] = newValue }
    }
}
