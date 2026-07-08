#if os(macOS)
import SwiftUI

/// Mac-only footer strip shown at the bottom of detail views.
/// Reminds the user of the privacy posture: direct-to-Cloudflare, device-local token.
/// Account name intentionally omitted — each zone detail already shows it in the header.
struct MacStatusBar: View {
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(FPColor.ok)
                    .frame(width: 5, height: 5)
                Text("mac.status.connected", bundle: .main)
                    .foregroundStyle(FPColor.textMuted)
            }
            Spacer(minLength: 16)
            Text("mac.status.keychain", bundle: .main)
                .foregroundStyle(FPColor.textMuted)
        }
        .font(.system(size: 11, design: .monospaced))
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
    }
    .frame(width: 600, height: 240)
}
#endif
