import SwiftUI
import CloudflareKit

struct PurgeConfirmView: View {
    let zone: Zone
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(FPColor.accentGlow)
                    .frame(width: 104, height: 104)
                    .blur(radius: 24)
                Circle()
                    .fill(FPColor.accent.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: "flame.fill")
                    .font(.system(size: 40, weight: .regular))
                    .foregroundStyle(FPColor.accent)
            }
            .padding(.top, 12)

            VStack(spacing: 10) {
                Text(
                    String(
                        localized: "purgeConfirm.title",
                        defaultValue: "Purge \(zone.name)?"
                    )
                )
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.3)
                .multilineTextAlignment(.center)

                Text("purgeConfirm.body", bundle: .main)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)

            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(FPColor.warn)
                Text("mac.purge.undoable", bundle: .main)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(FPColor.warn.opacity(0.10), in: Capsule())

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Button(role: .destructive) {
                    onConfirm()
                } label: {
                    Text("action.confirm", bundle: .main)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)

                Button(action: onCancel) {
                    Text("action.cancel", bundle: .main)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(minWidth: 340)
    }
}
