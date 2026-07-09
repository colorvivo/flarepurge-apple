#if os(macOS)
import SwiftUI

/// Generic purge-action card — port of `PurgeCard` in
/// `project/handoff/mac-mock1.jsx`. Both variants share the panel chrome;
/// only the icon tile tint and trailing button differ.
///
/// Variants:
/// - `.primary`: orange tinted icon tile, orange filled button (hero CTA)
/// - `.neutral`: panel-soft icon tile, ghost-bordered button
enum PurgeCardVariant {
    case primary
    case neutral
}

struct PurgeActionCard: View {
    let variant: PurgeCardVariant
    let icon: String
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let ctaLabel: LocalizedStringResource
    let action: () -> Void
    var isRunning: Bool = false

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 16) {
                iconTile
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.scaled(size: 14, weight: .semibold))
                        .tracking(-0.14)
                        .foregroundStyle(FPColor.text)
                    Text(subtitle)
                        .font(.scaled(size: 12))
                        .foregroundStyle(FPColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                trailingButton
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.panel)
            .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                    .strokeBorder(isHovering ? FPColor.accent.opacity(0.4) : FPColor.border, lineWidth: 1)
            )
            .animation(.easeOut(duration: 0.15), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .disabled(isRunning)
    }

    @ViewBuilder
    private var iconTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .fill(variant == .primary ? FPColor.accent.opacity(0.13) : FPColor.panelSoft)
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(variant == .primary ? FPColor.accent.opacity(0.25) : FPColor.border, lineWidth: 1)
            Image(systemName: icon)
                .font(.scaled(size: 18, weight: variant == .primary ? .semibold : .regular))
                .foregroundStyle(variant == .primary ? FPColor.accent : FPColor.textMuted)
        }
        .frame(width: 40, height: 40)
    }

    @ViewBuilder
    private var trailingButton: some View {
        switch variant {
        case .primary:
            HStack(spacing: 6) {
                if isRunning {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Color(red: 0x12/255, green: 0x0A/255, blue: 0))
                } else {
                    Image(systemName: "flame.fill")
                        .font(.scaled(size: 11, weight: .semibold))
                }
                Text(ctaLabel)
            }
            .font(.scaled(size: 13, weight: .semibold))
            .foregroundStyle(Color(red: 0x12/255, green: 0x0A/255, blue: 0))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(FPColor.accent, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    .blendMode(.overlay)
            )
            .shadow(color: FPColor.accent.opacity(0.2), radius: 8, x: 0, y: 4)
        case .neutral:
            HStack(spacing: 4) {
                Text(ctaLabel)
                Text("→").foregroundStyle(FPColor.textMuted)
            }
            .font(.scaled(size: 12, weight: .medium))
            .foregroundStyle(FPColor.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )
        }
    }
}

#Preview {
    VStack(spacing: 10) {
        PurgeActionCard(
            variant: .primary,
            icon: "flame.fill",
            title: "Purge everything",
            subtitle: "Clear the entire Cloudflare cache for this zone.",
            ctaLabel: "Purge cache",
            action: {}
        )
        PurgeActionCard(
            variant: .neutral,
            icon: "list.bullet",
            title: "Purge selective",
            subtitle: "By URL or hostname. Validates before sending.",
            ctaLabel: "Configure",
            action: {}
        )
    }
    .padding(24)
    .background(FPColor.bg)
    .frame(width: 720)
}
#endif
