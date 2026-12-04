#if os(macOS)
import SwiftUI

/// Mac-only footer strip shown at the bottom of detail views.
/// Reminds the user of the privacy posture: direct-to-Cloudflare, device-local token.
/// Account name intentionally omitted — each zone detail already shows it in the header.
struct MacStatusBar: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let offline = appState.networkStatus == .offline
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(offline ? FPColor.err : FPColor.ok)
                    .frame(width: 5, height: 5)
                    .accessibilityHidden(true)
                Text(offline ? "mac.status.offline" : "mac.status.connected", bundle: .main)
                    .foregroundStyle(offline ? FPColor.err : FPColor.textMuted)
            }
            Spacer(minLength: 16)
            Text("mac.status.keychain", bundle: .main)
                .foregroundStyle(FPColor.textMuted)
        }
        .fpFont(size: 11, design: .monospaced)
        .tracking(0.44)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 28)
        .background(FPColor.bgChrome)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(FPColor.border),
            alignment: .top
        )
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(spacing: 0) {
        Color.black.frame(height: 200)
        MacStatusBar()
            .environment(AppState(demoMode: true))
    }
    .frame(width: 600, height: 240)
}
#endif
