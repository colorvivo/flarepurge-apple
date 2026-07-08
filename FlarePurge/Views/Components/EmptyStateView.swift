import SwiftUI

struct EmptyStateView: View {
    let systemImage: String
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource?
    let action: Action?

    struct Action {
        let title: LocalizedStringResource
        let handler: () -> Void
    }

    init(
        systemImage: String,
        title: LocalizedStringResource,
        subtitle: LocalizedStringResource? = nil,
        action: Action? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 22) {
            heroIcon
            VStack(spacing: 10) {
                Text(title)
                    #if os(iOS)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    #else
                    .font(.title3.weight(.semibold))
                    #endif
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let action {
                Button(action: action.handler) {
                    Text(action.title)
                        #if os(iOS)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(FPColor.accent, in: Capsule())
                        .shadow(color: FPColor.accent.opacity(0.35), radius: 12, x: 0, y: 6)
                        #endif
                }
                #if os(iOS)
                .buttonStyle(.plain)
                #else
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                #endif
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var heroIcon: some View {
        #if os(iOS)
        ZStack {
            // Orange glow halo
            Circle()
                .fill(FPColor.accentGlow)
                .frame(width: 140, height: 140)
                .blur(radius: 28)
            // Inner tinted circle
            Circle()
                .fill(FPColor.accent.opacity(0.08))
                .frame(width: 96, height: 96)
            Circle()
                .strokeBorder(FPColor.accent.opacity(0.3), lineWidth: 1.5)
                .frame(width: 96, height: 96)
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(FPColor.accent)
                .symbolRenderingMode(.hierarchical)
        }
        #else
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(FPColor.accentGlow)
                .frame(width: 96, height: 96)
                .blur(radius: 18)
            Circle()
                .fill(.primary.opacity(0.04))
                .frame(width: 72, height: 72)
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(FPColor.accent.opacity(0.85))
                .symbolRenderingMode(.hierarchical)
        }
        #endif
    }
}
