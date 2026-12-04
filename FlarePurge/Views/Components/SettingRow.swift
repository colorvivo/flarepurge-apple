#if os(macOS)
import SwiftUI

/// Row inside a settings card — port of `SettingRow` in `mac-mock3.jsx`.
/// Label + optional sub-label left, arbitrary control right. Thin divider between rows.
struct SettingRow<Trailing: View>: View {
    let label: LocalizedStringResource
    var sub: LocalizedStringResource?
    var first: Bool = false
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .fpFont(size: 13, weight: .medium)
                    .foregroundStyle(FPColor.text)
                if let sub {
                    Text(sub)
                        .fpFont(size: 12)
                        .foregroundStyle(FPColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 16)
        .overlay(alignment: .top) {
            if !first {
                Rectangle()
                    .fill(FPColor.borderSoft)
                    .frame(height: 1)
            }
        }
    }
}

/// Wrapper that lays out SettingRows inside a panel-bordered card.
struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .padding(.horizontal, 18)
        .background(FPColor.panel)
        .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }
}

/// Select-style chip button — port of `Select` in `mac-mock3.jsx`.
struct FPSelectChip<T: Hashable>: View {
    @Binding var selection: T
    let options: [(T, String)]

    var body: some View {
        Menu {
            ForEach(options, id: \.0) { option in
                Button {
                    selection = option.0
                } label: {
                    Text(option.1)
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(currentLabel)
                    .foregroundStyle(FPColor.text)
                Image(systemName: "chevron.down")
                    .fpFont(size: 9, weight: .semibold)
                    .foregroundStyle(FPColor.textMuted)
            }
            .fpFont(size: 12)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var currentLabel: String {
        options.first(where: { $0.0 == selection })?.1 ?? ""
    }
}

/// Custom pill toggle — port of the `Toggle` component in `mac-mock3.jsx`.
/// 36×22 pill with orange fill when ON + white handle with subtle shadow.
struct FPToggle: View {
    @Binding var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? FPColor.accent : FPColor.border)
                    .frame(width: 36, height: 22)
                Circle()
                    .fill(.white)
                    .frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.4), radius: 1, x: 0, y: 1)
                    .padding(2)
            }
            .fpAnimation(.easeOut(duration: 0.18), value: isOn)
        }
        .buttonStyle(.fpFocusRing(cornerRadius: 11))
        // The row supplies the label; the switch reports its state.
        .accessibilityValue(Text(isOn ? "a11y.on" : "a11y.off", bundle: .main))
        .accessibilityAddTraits(.isToggle)
    }
}

/// Keyboard shortcut chip — port of the shortcut chip in `mac-mock3.jsx`.
struct KeyboardChip: View {
    let keys: String   // e.g. "⌘ ⇧ P" or "⌘ ⌥ 1"

    var body: some View {
        Text(keys)
            .fpFont(size: 12, design: .monospaced)
            .foregroundStyle(FPColor.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )
    }
}
#endif
