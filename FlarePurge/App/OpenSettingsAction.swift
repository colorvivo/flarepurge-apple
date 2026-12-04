import SwiftUI

/// Lets any view open Settings via the environment. On Mac it opens the
/// `Settings` scene window (UX audit 2026-12, U-14; it used to be a modal
/// sheet); the App wires it to SwiftUI's `openSettings`.
private struct OpenSettingsActionKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var openSettingsAction: () -> Void {
        get { self[OpenSettingsActionKey.self] }
        set { self[OpenSettingsActionKey.self] = newValue }
    }
}
