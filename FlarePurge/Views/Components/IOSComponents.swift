#if os(iOS)
import SwiftUI

// MARK: - Globe icon
/// Circle with border at `color@40%` + fill at `color@8%` and a globe
/// glyph centered. Ported from `GlobeIcon` in the iOS handoff.
struct IOSGlobeIcon: View {
    var size: CGFloat = 38
    var color: Color = FPColor.iOS.green

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.08))
            Circle()
                .strokeBorder(color.opacity(0.4), lineWidth: 1.5)
            Image(systemName: "globe")
                .font(.system(size: size * 0.45, weight: .regular))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - IPill (Active / OK / Draft etc)
struct IOSPill: View {
    var color: Color = FPColor.iOS.green
    let label: String
    var soft: Bool = true

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.2)
            .foregroundStyle(soft ? color : .black)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                soft ? color.opacity(0.14) : color,
                in: Capsule()
            )
    }
}

// MARK: - Star icon
struct IOSStarIcon: View {
    let filled: Bool
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: filled ? "star.fill" : "star")
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(filled ? FPColor.iOS.yellow : FPColor.iOS.mutedDim)
    }
}

// MARK: - Chevron
struct IOSChevron: View {
    var color: Color = FPColor.iOS.mutedDim
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(color)
    }
}

// MARK: - Overline label (§ CAPS)
struct IOSOverline: View {
    let text: String
    var color: Color = FPColor.iOS.mutedDim

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(color)
    }
}

// MARK: - Meta cell (label + value, optionally mono)
struct IOSMetaCell: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            IOSOverline(text: label)
            Text(value)
                .font(
                    mono
                        ? .system(size: 14, weight: .medium, design: .monospaced)
                        : .system(size: 14, weight: .medium)
                )
                .foregroundStyle(FPColor.iOS.text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Card wrapper
struct IOSCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.iOS.card)
            .clipShape(RoundedRectangle(cornerRadius: FPRadiusIOS.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadiusIOS.card, style: .continuous)
                    .strokeBorder(FPColor.iOS.border, lineWidth: 1)
            )
    }
}

// MARK: - Search bar (not native, always visible)
struct IOSSearchBar: View {
    @Binding var text: String
    let placeholder: LocalizedStringResource
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(FPColor.iOS.muted)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 15))
                        .foregroundStyle(FPColor.iOS.muted)
                }
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(FPColor.iOS.text)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { focused = false }
            }
            if !text.isEmpty {
                Button {
                    text = ""
                    focused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(FPColor.iOS.muted)
                }
                .buttonStyle(.plain)
            }
            if focused {
                Button {
                    focused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(FPColor.iOS.accent)
                        .padding(.leading, 2)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(FPColor.iOS.card)
        .clipShape(RoundedRectangle(cornerRadius: FPRadiusIOS.search, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadiusIOS.search, style: .continuous)
                .strokeBorder(focused ? FPColor.iOS.accent.opacity(0.5) : FPColor.iOS.border,
                              lineWidth: 1)
        )
    }
}

// MARK: - Account pill (top-right)
struct IOSAccountPill: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(FPColor.iOS.accent.opacity(0.2))
                        .frame(width: 22, height: 22)
                    Image(systemName: "person.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FPColor.iOS.accent)
                }
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FPColor.iOS.accent)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FPColor.iOS.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Round icon button (40pt)
struct IOSRoundIconButton: View {
    let systemImage: String
    var tint: Color = FPColor.iOS.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(FPColor.iOS.card, in: Circle())
                .overlay(Circle().strokeBorder(FPColor.iOS.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Floating CTA (Purge N favorites)
struct IOSFloatingCTA: View {
    let label: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 16, weight: .bold))
                Text(label)
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(
                LinearGradient(
                    colors: [FPColor.iOS.accent, FPColor.iOS.accentHot],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: Capsule()
            )
            .shadow(color: FPColor.iOS.accent.opacity(0.35), radius: 18, x: 0, y: 10)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Floating tab bar (custom pill)
/// Tab identifier — extracted from IOSFloatingTabBar so consumers can hold
/// State without naming the generic instantiation.
enum IOSTabID: Hashable { case zones, settings }

/// 3-slot pill: [Zones] · [Bulk flame menu] · [Settings]. The center slot is
/// not a tab — it's a Menu trigger. Per 1.6.1 feedback the bulk icon lives
/// inside the tab bar, centered between the two tabs.
struct IOSFloatingTabBar<BulkContent: View>: View {
    typealias Tab = IOSTabID
    @Binding var active: Tab
    @ViewBuilder let bulkMenu: () -> BulkContent

    var body: some View {
        HStack(spacing: 6) {
            tabButton(.zones, system: "globe", label: "Zones")
            bulkButton
            tabButton(.settings, system: "gearshape.fill", label: "Settings")
        }
        .padding(6)
        .background(.ultraThinMaterial, in: Capsule())
        .background(FPColor.iOS.bgElev.opacity(0.88), in: Capsule())
        .overlay(Capsule().strokeBorder(FPColor.iOS.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 18, x: 0, y: 10)
    }

    @ViewBuilder
    private func tabButton(_ tab: Tab, system: String, label: LocalizedStringResource) -> some View {
        let isActive = active == tab
        Button {
            withAnimation(.easeOut(duration: 0.18)) { active = tab }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: system)
                    .font(.system(size: 18, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(isActive ? FPColor.iOS.accent : FPColor.iOS.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
    }

    private var bulkButton: some View {
        Menu {
            bulkMenu()
        } label: {
            ZStack {
                Circle()
                    .fill(FPColor.iOS.accent)
                Image(systemName: "flame.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 48, height: 48)
            .shadow(color: FPColor.iOS.accent.opacity(0.35), radius: 12, x: 0, y: 5)
        }
        .menuOrder(.fixed)
        .buttonStyle(.plain)
    }
}

// MARK: - Purge gradient CTA (primary action on zone detail)
struct IOSPurgeGradientCTA: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: FPRadiusIOS.iconChip, style: .continuous)
                        .fill(.white.opacity(0.2))
                    Image(systemName: "flame.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.9))
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(16)
            .background(
                LinearGradient(
                    colors: [FPColor.iOS.accent, FPColor.iOS.accentHot],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: FPRadiusIOS.card, style: .continuous)
            )
            .shadow(color: FPColor.iOS.accent.opacity(0.35), radius: 30, x: 0, y: 10)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Neutral action card (Selective purge / Copy zone ID)
struct IOSActionCard: View {
    let icon: String
    var iconColor: Color = FPColor.iOS.accent
    let title: LocalizedStringResource
    var subtitle: LocalizedStringResource?
    var monoAccessory: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: FPRadiusIOS.iconChip, style: .continuous)
                        .fill(FPColor.iOS.cardSoft)
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FPColor.iOS.text)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(FPColor.iOS.muted)
                    }
                    if let monoAccessory {
                        Text(monoAccessory)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(FPColor.iOS.mutedDim)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 6)
                IOSChevron()
            }
            .padding(14)
            .background(FPColor.iOS.card)
            .clipShape(RoundedRectangle(cornerRadius: FPRadiusIOS.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadiusIOS.card, style: .continuous)
                    .strokeBorder(FPColor.iOS.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
#endif
