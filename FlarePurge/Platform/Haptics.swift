import Foundation
#if canImport(UIKit)
import UIKit
#endif

enum Haptic {
    case lightSelection
    case mediumImpact
    case success
    case error
    case warning

    @MainActor
    func play() {
        #if canImport(UIKit) && !os(watchOS)
        let defaults = UserDefaults(suiteName: Constants.Storage.preferencesSuiteName) ?? .standard
        let enabled = defaults.object(forKey: "flarepurge.haptics") as? Bool ?? true
        guard enabled else { return }

        switch self {
        case .lightSelection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .mediumImpact:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        #endif
    }
}
