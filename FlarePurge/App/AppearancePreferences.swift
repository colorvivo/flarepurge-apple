import Foundation

/// Shared tables for the two "runtime" user-facing preferences we expose
/// in Settings: the appearance (color scheme) override and the language
/// override. Both are persisted as plain strings in the App Group
/// UserDefaults so iOS and Mac use the same keys and values.

enum AppColorSchemeOption: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    /// Localised label for the picker row.
    var displayName: String {
        switch self {
        case .system:
            return String(localized: "settings.colorScheme.system",
                          defaultValue: "Automatic")
        case .light:
            return String(localized: "settings.colorScheme.light",
                          defaultValue: "Light")
        case .dark:
            return String(localized: "settings.colorScheme.dark",
                          defaultValue: "Dark")
        }
    }
}

/// 21 supported localisations plus "system" (honours the device
/// preference). When the user picks a specific language we stash it in
/// the standard `AppleLanguages` UserDefaults key — the change is
/// applied on next launch because Foundation resolves bundle
/// localisations at process start.
struct AppLanguageOption: Identifiable, Hashable {
    let id: String
    let displayName: String

    static let system = AppLanguageOption(
        id: "system",
        displayName: String(localized: "settings.language.system",
                            defaultValue: "System default")
    )

    /// Names displayed in the language's own script — makes the picker
    /// self-descriptive no matter which UI language the user is in.
    static let supported: [AppLanguageOption] = [
        .system,
        .init(id: "en", displayName: "English"),
        .init(id: "es", displayName: "Español"),
        .init(id: "es-MX", displayName: "Español (México)"),
        .init(id: "ca", displayName: "Català"),
        .init(id: "fr", displayName: "Français"),
        .init(id: "pt-PT", displayName: "Português"),
        .init(id: "it", displayName: "Italiano"),
        .init(id: "de", displayName: "Deutsch"),
        .init(id: "nl", displayName: "Nederlands"),
        .init(id: "nb", displayName: "Norsk"),
        .init(id: "sv", displayName: "Svenska"),
        .init(id: "zh-Hans", displayName: "中文（简体）"),
        .init(id: "ko", displayName: "한국어"),
        .init(id: "ja", displayName: "日本語"),
        .init(id: "ar", displayName: "العربية"),
        .init(id: "ro", displayName: "Română"),
        .init(id: "pl", displayName: "Polski"),
        .init(id: "th", displayName: "ไทย"),
        .init(id: "hu", displayName: "Magyar"),
        .init(id: "el", displayName: "Ελληνικά"),
        .init(id: "he", displayName: "עברית")
    ]
}

enum AppLanguageApplier {
    /// Persists the chosen language to the standard `AppleLanguages`
    /// key (or clears it if the user picked "system"). The change takes
    /// effect on the next launch.
    static func apply(_ code: String) {
        if code == "system" {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([code], forKey: "AppleLanguages")
        }
        UserDefaults.standard.synchronize()
    }
}
