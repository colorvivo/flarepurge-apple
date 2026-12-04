import SwiftUI

/// Shown in Settings when the remote kill switch (`PinningKillSwitch`) turned
/// certificate pinning off for this session (security audit 2026-12, M-01).
/// Pinning off is a deliberate emergency state; the user should be able to see it.
struct PinningDisabledNotice: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill")
                .fpFont(size: 18, weight: .semibold)
                .foregroundStyle(FPColor.warn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "settings.pinningOff.title",
                            defaultValue: "Certificate pinning is off"))
                    .fpFont(size: 14, weight: .semibold)
                    .foregroundStyle(.primary)
                Text(String(localized: "settings.pinningOff.body",
                            defaultValue: "FlarePurge's remote switch turned certificate pinning off for this session, usually because Cloudflare is changing certificates. Connections still use standard TLS validation. Pinning turns back on by itself within 7 days unless the switch is confirmed again."))
                    .fpFont(size: 12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(FPColor.warn.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(FPColor.warn.opacity(0.35), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}
