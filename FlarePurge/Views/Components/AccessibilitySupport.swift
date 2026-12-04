import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Reduce Motion

/// `.animation(_:value:)` that turns itself off when the user asks to reduce
/// motion (UX audit 2026-12, A-11). Use it instead of the plain modifier for
/// springs, scales and moves.
private struct ReduceMotionAnimation<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation?
    let value: V

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    func fpAnimation<V: Equatable>(_ animation: Animation?, value: V) -> some View {
        modifier(ReduceMotionAnimation(animation: animation, value: value))
    }
}

/// Transitions that fall back to a plain fade with Reduce Motion on: scales and
/// slides are the movements that bother people, opacity is fine.
enum FPTransition {
    static func moveOrFade(edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    static func scaleOrFade(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity)
    }
}

// MARK: - Announcements

/// Speaks a status message with VoiceOver (WCAG 4.1.3, UX audit 2026-12, A-5).
/// iOS uses SwiftUI's `AccessibilityNotification`; macOS posts an
/// `NSAccessibility` announcement request with high priority so it is not
/// dropped while focus moves (a sheet closing, for example).
@MainActor
enum Announcer {
    static func announce(_ message: String) {
        guard !message.isEmpty else { return }
        #if os(macOS)
        let element: Any = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp as Any
        NSAccessibility.post(
            element: element,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
        #else
        AccessibilityNotification.Announcement(message).post()
        #endif
    }
}

// MARK: - Purge sheet tracking

/// Counts a purge sheet in `AppState.presentedPurgeSheets` while it is on
/// screen, so menu shortcuts such as ⌘⌫ step aside and reach the sheet.
private struct PurgeSheetCounter: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content
            .onAppear { appState.presentedPurgeSheets += 1 }
            .onDisappear { appState.presentedPurgeSheets = max(0, appState.presentedPurgeSheets - 1) }
    }
}

extension View {
    func countsAsPurgeSheet() -> some View {
        modifier(PurgeSheetCounter())
    }
}

// MARK: - Text that must not be truncated (A-2)

/// The data a destructive action acts on (a zone name, a URL to purge) is
/// never cut: it wraps instead (WCAG 1.4.4, 3.3.4).
private struct CriticalText: ViewModifier {
    func body(content: Content) -> some View {
        content
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Secondary text (account names, IDs) stays on one line at normal sizes and
/// wraps at accessibility sizes, where one line would show "cv01c…".
private struct AccessibilityLineLimit: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let limit: Int

    func body(content: Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            content.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        } else {
            content.lineLimit(limit).truncationMode(.middle)
        }
    }
}

extension View {
    func criticalText() -> some View { modifier(CriticalText()) }
    func axLineLimit(_ limit: Int = 1) -> some View { modifier(AccessibilityLineLimit(limit: limit)) }
}

// MARK: - Keyboard focus (A-13)

/// Plain button style with a visible focus ring for keyboard navigation
/// (WCAG 2.4.7). The custom cards and segments draw their own background,
/// so the system ring was easy to lose; this one follows the shape.
struct FPFocusRingButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        FocusRingLabel(configuration: configuration, cornerRadius: cornerRadius)
    }

    private struct FocusRingLabel: View {
        @Environment(\.isFocused) private var isFocused
        let configuration: ButtonStyleConfiguration
        let cornerRadius: CGFloat

        var body: some View {
            configuration.label
                .opacity(configuration.isPressed ? 0.75 : 1)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(FPColor.accentText, lineWidth: 2)
                        .opacity(isFocused ? 1 : 0)
                )
        }
    }
}

extension ButtonStyle where Self == FPFocusRingButtonStyle {
    static var fpFocusRing: FPFocusRingButtonStyle { FPFocusRingButtonStyle() }
    static func fpFocusRing(cornerRadius: CGFloat) -> FPFocusRingButtonStyle {
        FPFocusRingButtonStyle(cornerRadius: cornerRadius)
    }
}
