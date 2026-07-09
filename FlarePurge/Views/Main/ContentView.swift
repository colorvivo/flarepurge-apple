import SwiftUI
import CloudflareKit
#if canImport(AppKit)
import AppKit
#endif

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            switch appState.authStatus {
            case .unauthenticated, .failed:
                NavigationStack {
                    TokenWizardView(appState: appState)
                        #if os(macOS)
                        .padding(.horizontal, 24)
                        .background(FPColor.bg)
                        #endif
                }
            case .authenticating:
                #if os(macOS)
                ZStack {
                    FPColor.bg.ignoresSafeArea()
                    ProgressView()
                        .controlSize(.large)
                        .tint(FPColor.accent)
                }
                #else
                ProgressView()
                #endif
            case .authenticated:
                AuthenticatedRootView()
            }
        }
        .modifier(DemoModeAppearance())
        .task {
            // Refresh the certificate-pinning kill switch (decision #13) from
            // flarepurge.com/status.json. The fetched value is cached and takes
            // effect on the next launch. Skipped during screenshot/demo runs.
            guard !DemoMode.isEnabled else { return }
            await PinningKillSwitch.shared.refresh()
        }
    }
}

/// Screenshot helper — lets the UI tests pick light or dark via the
/// `-FPDemoAppearance` launch arg so we can ship both variants to App
/// Store Connect. Without the arg the app follows the system appearance
/// (which is what real users experience via the Settings picker). In
/// demo mode on Mac we also force the window to 1440×900, one of the
/// App Store-accepted screenshot sizes.
private struct DemoModeAppearance: ViewModifier {
    func body(content: Content) -> some View {
        let appearanceApplied: AnyView = {
            if let forced = DemoMode.forcedAppearance {
                return AnyView(content.preferredColorScheme(forced))
            } else {
                return AnyView(content)
            }
        }()

        #if os(macOS)
        return appearanceApplied
            .onAppear {
                guard DemoMode.isEnabled else { return }
                DispatchQueue.main.async {
                    resizeKeyWindowForScreenshots()
                }
            }
        #else
        return appearanceApplied
        #endif
    }

    #if os(macOS)
    private func resizeKeyWindowForScreenshots() {
        // Force the AppKit appearance app-wide. SwiftUI's
        // `.preferredColorScheme` is usually enough, but the user's host
        // Mac can keep the window glued to the system appearance in edge
        // cases (especially for window chrome/title bars). Setting
        // `NSApp.appearance` is the bulletproof fallback.
        if let forced = DemoMode.forcedAppearance {
            let named: NSAppearance.Name = forced == .dark ? .darkAqua : .aqua
            NSApp.appearance = NSAppearance(named: named)
        }

        guard let window = NSApplication.shared.windows.first(where: { $0.isVisible && !$0.isSheet }) else { return }
        if let forced = DemoMode.forcedAppearance {
            let named: NSAppearance.Name = forced == .dark ? .darkAqua : .aqua
            window.appearance = NSAppearance(named: named)
        }

        let target = NSSize(width: 1440, height: 900)
        var frame = window.frame
        frame.size = target
        if let screen = window.screen ?? NSScreen.main {
            let screenFrame = screen.visibleFrame
            frame.origin.x = screenFrame.midX - target.width / 2
            frame.origin.y = screenFrame.midY - target.height / 2
        }
        window.setFrame(frame, display: true, animate: false)
    }
    #endif
}

struct AuthenticatedRootView: View {
    @Environment(\.layoutStyle) private var layoutStyle

    var body: some View {
        switch layoutStyle {
        case .compact:
            MainTabView()
        case .regular, .desktop:
            MainSidebarView()
        }
    }
}
