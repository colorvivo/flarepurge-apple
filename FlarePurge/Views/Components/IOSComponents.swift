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
                .fpFont(size: size * 0.45, weight: .regular)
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
            .fpFont(size: 11, weight: .semibold)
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
            .fpFont(size: size, weight: .regular)
            .foregroundStyle(filled ? FPColor.iOS.yellow : FPColor.iOS.mutedDim)
    }
}

// MARK: - Chevron
struct IOSChevron: View {
    var color: Color = FPColor.iOS.mutedDim
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: "chevron.right")
            .fpFont(size: size, weight: .semibold)
            .foregroundStyle(color)
    }
}

// MARK: - Overline label (§ CAPS)
struct IOSOverline: View {
    let text: String
    var color: Color = FPColor.iOS.mutedDim

    var body: some View {
        Text(text.uppercased())
            .fpFont(size: 10, weight: .semibold)
            .tracking(0.8)
            .foregroundStyle(color)
            // VoiceOver reads the original casing, not the shouty capitals.
            .accessibilityLabel(Text(text))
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
                .fpFont(size: 14, weight: .medium, design: mono ? .monospaced : .default)
                .foregroundStyle(FPColor.iOS.text)
                .axLineLimit()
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
                .fpFont(size: 15, weight: .medium)
                .foregroundStyle(FPColor.iOS.muted)
                .accessibilityHidden(true)
            // A real prompt (not a Text drawn behind an empty-titled field) so
            // VoiceOver and Voice Control get the field's name (A-4).
            TextField(text: $text, prompt: Text(placeholder).foregroundStyle(FPColor.iOS.muted)) {
                Text(placeholder)
            }
                    .textFieldStyle(.plain)
                    .fpFont(size: 15)
                    .foregroundStyle(FPColor.iOS.text)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { focused = false }
            if !text.isEmpty {
                Button {
                    text = ""
                    focused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .fpFont(size: 15)
                        .foregroundStyle(FPColor.iOS.muted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("a11y.clearSearch", bundle: .main))
            }
            if focused {
                Button {
                    focused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .fpFont(size: 15, weight: .medium)
                        .foregroundStyle(FPColor.iOS.accentText)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("a11y.hideKeyboard", bundle: .main))
                .transition(.opacity)
            }
        }
        .fpAnimation(.easeOut(duration: 0.15), value: focused)
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(minHeight: 44)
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
                        .fpFont(size: 11, weight: .semibold)
                        .foregroundStyle(FPColor.iOS.accentText)
                }
                Text(name)
                    .fpFont(size: 14, weight: .semibold)
                    .foregroundStyle(FPColor.iOS.accentText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FPColor.iOS.accent.opacity(0.12), in: Capsule())
            // 44 pt hit target around the 34 pt capsule (A-9).
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(name))
        .accessibilityHint(Text("a11y.accountPill.hint", bundle: .main))
        .accessibilityIdentifier("accountPill")
    }
}

// MARK: - Round icon button (40pt)
struct IOSRoundIconButton: View {
    let systemImage: String
    var tint: Color = FPColor.iOS.accentText
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .fpFont(size: 15, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(FPColor.iOS.card, in: Circle())
                .overlay(Circle().strokeBorder(FPColor.iOS.border, lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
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
                    .fpFont(size: 16, weight: .bold)
                Text(label)
                    .fpFont(size: 16, weight: .bold)
            }
            .foregroundStyle(FPColor.onAccent)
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

// MARK: - Tabs
enum IOSTabID: Hashable {
    case zones, history, settings
    /// A screen of the linked edition, by contribution ID.
    case edition(String)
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
                        .fpFont(size: 20, weight: .semibold)
                        .foregroundStyle(FPColor.onAccent)
                }
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)

                // Near-black text on the orange, at full opacity: white gave 2.65:1
                // and 85 % of #1A1A1A drops to 4.22:1 (A-8).
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fpFont(size: 17, weight: .bold)
                        .foregroundStyle(FPColor.onAccent)
                    Text(subtitle)
                        .fpFont(size: 13)
                        .foregroundStyle(FPColor.onAccent)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .fpFont(size: 14, weight: .bold)
                    .foregroundStyle(FPColor.onAccent)
                    .accessibilityHidden(true)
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
    var iconColor: Color = FPColor.iOS.accentText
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
                        .fpFont(size: 18, weight: .semibold)
                        .foregroundStyle(iconColor)
                }
                .frame(width: 44, height: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .fpFont(size: 16, weight: .semibold)
                        .foregroundStyle(FPColor.iOS.text)
                    if let subtitle {
                        Text(subtitle)
                            .fpFont(size: 13)
                            .foregroundStyle(FPColor.iOS.muted)
                    }
                    if let monoAccessory {
                        Text(monoAccessory)
                            .fpFont(size: 12, design: .monospaced)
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
