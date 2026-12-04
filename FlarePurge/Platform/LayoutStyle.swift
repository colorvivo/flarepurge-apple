import SwiftUI

enum LayoutStyle {
    case compact   // iPhone portrait, iPad slide-over
    case regular   // iPad split view, iPhone landscape large
    case desktop   // Mac window

    var isCompact: Bool { self == .compact }
    var isRegular: Bool { self == .regular }
    var isDesktop: Bool { self == .desktop }
}

struct LayoutStyleKey: EnvironmentKey {
    static let defaultValue: LayoutStyle = {
        #if os(macOS)
        return DemoMode.forcedLayout ?? .desktop
        #else
        return .compact
        #endif
    }()
}

extension EnvironmentValues {
    var layoutStyle: LayoutStyle {
        get { self[LayoutStyleKey.self] }
        set { self[LayoutStyleKey.self] = newValue }
    }
}

struct AdaptiveLayoutModifier: ViewModifier {
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSize
    #endif

    func body(content: Content) -> some View {
        content.environment(\.layoutStyle, resolved)
    }

    private var resolved: LayoutStyle {
        #if os(macOS)
        return DemoMode.forcedLayout ?? .desktop
        #else
        return hSize == .regular ? .regular : .compact
        #endif
    }
}

extension View {
    func adaptiveLayout() -> some View {
        modifier(AdaptiveLayoutModifier())
    }
}
