import SwiftUI
import CloudflareKit
#if canImport(AppKit)
import AppKit
#endif

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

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
                        .tint(FPColor.accentText)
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
        // Pick up favorites changed on another device when the app comes back
        // to the foreground, not only when the zone list reloads. There are no
        // CloudKit push subscriptions (they'd need the Push entitlement), so
        // this and the zone loads are the sync points.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // Purges made by an extension of the app since it was last active.
            appState.drainHistoryInbox()
            guard case .authenticated = appState.authStatus else { return }
            Task { await appState.favoritesRepository.sync() }
        }
        .onAppear {
            appState.drainHistoryInbox()
            #if DEBUG
            // Screenshot runs: `-FPOpenURL flarepurge://…` follows a link at
            // launch without the system's "Open in FlarePurge?" prompt. Same
            // validation and confirmation sheet as a real link.
            let args = ProcessInfo.processInfo.arguments
            if appState.isDemoMode, let index = args.firstIndex(of: "-FPOpenURL"), index + 1 < args.count,
               let url = URL(string: args[index + 1]) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { appState.handleOpenURL(url) }
            }
            #endif
        }
        // flarepurge:// links (DeepLink). They never purge by themselves:
        // a purge link opens the confirmation sheet.
        .onOpenURL { url in appState.handleOpenURL(url) }
        #if os(macOS)
        // Open links in the existing window instead of a new one.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        #endif
        .alert(
            Text("link.problem.title", bundle: .main),
            isPresented: Binding(get: { appState.linkProblem != nil },
                                 set: { if !$0 { appState.linkProblem = nil } }),
            presenting: appState.linkProblem
        ) { _ in
            Button {
                appState.linkProblem = nil
            } label: {
                Text("action.done", bundle: .main)
            }
        } message: { problem in
            Text(problem.message)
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
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle

    var body: some View {
        Group {
            switch layoutStyle {
            case .compact:
                MainTabView()
            case .regular, .desktop:
                MainSidebarView()
            }
        }
        .task(id: appState.activeAccount?.id) {
            await appState.refreshTokenExpiryIfNeeded()
        }
        // A purge from the list, the detail or a menu that waits out
        // Cloudflare's rate limit shows its countdown at the top (sheets
        // show their own).
        .purgeWaitInset(.root)
        .sheet(item: Binding(get: { appState.rootSheet }, set: { appState.rootSheet = $0 })) { sheet in
            switch sheet {
            case .zone(let zone):
                LinkedZoneSheet(zone: zone)
            case .purge(let request):
                LinkPurgeSheet(request: request)
                    .presentationDetents([.large])
            case .edition(let contribution):
                contribution.view
                    .presentationDetents([.large])
            }
        }
    }
}
