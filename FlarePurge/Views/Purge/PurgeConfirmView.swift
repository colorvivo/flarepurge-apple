import SwiftUI
import CloudflareKit

/// "Purge everything" confirmation (UX audit 2026-12, U-1 / U-2 / A-3):
/// - the title names the zone and is localized ("¿Purgar colorvivo.com?");
/// - the destructive button says what it does ("Purge everything") and is
///   never the default action: Return does nothing, Esc cancels, the
///   destructive shortcut is the explicit ⌘⌫, and focus starts on Cancel;
/// - it scrolls, so at accessibility text sizes the full zone name and both
///   buttons stay reachable (the sheet also opens at the large detent there).
struct PurgeConfirmView: View {
    let zone: Zone
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var focused: Field?

    private enum Field: Hashable {
        case cancel
        case confirm
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !dynamicTypeSize.isAccessibilitySize {
                    icon
                }
                title
                if dynamicTypeSize.isAccessibilitySize {
                    // Buttons before the long explanation so they're on screen.
                    buttons
                    explanation
                } else {
                    explanation
                    buttons
                }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(minWidth: 340)
        .defaultFocus($focused, .cancel)
    }

    private var icon: some View {
        ZStack {
            Circle()
                .fill(FPColor.accentGlow)
                .frame(width: 104, height: 104)
                .blur(radius: 24)
            Circle()
                .fill(FPColor.accent.opacity(0.14))
                .frame(width: 84, height: 84)
            Image(systemName: "flame.fill")
                .fpFont(size: 40, weight: .regular)
                .foregroundStyle(FPColor.accentText)
        }
        .padding(.top, 12)
        .accessibilityHidden(true)
    }

    private var title: some View {
        Text(String(localized: "purgeConfirm.title", defaultValue: "Purge \(zone.name)?"))
            .fpFont(size: 22, weight: .semibold)
            .tracking(-0.3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var explanation: some View {
        VStack(spacing: 16) {
            Text("purgeConfirm.body", bundle: .main)
                .fpFont(size: 13)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)

            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .fpFont(size: 12)
                    .foregroundStyle(FPColor.warn)
                    .accessibilityHidden(true)
                Text("mac.purge.undoable", bundle: .main)
                    .fpFont(size: 11, weight: .medium, design: .monospaced)
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(FPColor.warn.opacity(0.10), in: Capsule())
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button(role: .destructive) {
                onConfirm()
            } label: {
                Text("zoneDetail.purgeEverything.cta", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.delete, modifiers: .command)
            .focused($focused, equals: .confirm)
            .accessibilityHint(Text("a11y.purgeConfirm.hint", bundle: .main))

            Button(action: onCancel) {
                Text("action.cancel", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .keyboardShortcut(.cancelAction)
            .focused($focused, equals: .cancel)
        }
    }
}
