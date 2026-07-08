import SwiftUI

/// Lets any view trigger the app's Settings sheet via the environment.
///
/// We replaced SwiftUI's native `Settings { … }` scene (which produced a
/// non-modal floating window on Mac and occasionally duplicated the
/// "Settings…" menu item) with a `.sheet` anchored on the main window.
/// The `@State` flag that drives the sheet lives at the `App` level, so
/// any descendant view that needs to open Settings — the sidebar row, a
/// keyboard shortcut, the menu bar command — reads the callback from
/// here.
private struct OpenSettingsActionKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var openSettingsAction: () -> Void {
        get { self[OpenSettingsActionKey.self] }
        set { self[OpenSettingsActionKey.self] = newValue }
    }
}
