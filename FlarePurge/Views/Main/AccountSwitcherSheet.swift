#if os(iOS)
import SwiftUI
import CloudflareKit

/// iOS account switcher sheet — port of `ios-03-account-switcher.png`.
/// Presentation: `.medium` detent. Rows with flame avatar + email + mono
/// zone count. Active row marked with accent checkmark. Bottom row
/// "+ Add API key" opens the AddAccountSheet flow.
struct AccountSwitcherSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let onAddAccount: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IOSOverline(text: String(localized: "accountSwitcher.eyebrow", defaultValue: "Switch account"), color: FPColor.iOS.mutedDim)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 14)

            VStack(spacing: 0) {
                ForEach(Array(appState.accounts.enumerated()), id: \.element.id) { index, account in
                    Button {
                        appState.switchToAccount(account)
                        dismiss()
                    } label: {
                        accountRow(account: account, isActive: account.id == appState.activeAccount?.id)
                    }
                    .buttonStyle(.plain)
                    // The active account was only shown by color and a check (A-6).
                    .accessibilityAddTraits(account.id == appState.activeAccount?.id ? [.isSelected] : [])

                    if index < appState.accounts.count - 1 {
                        Rectangle()
                            .fill(FPColor.iOS.borderSoft)
                            .frame(height: 1)
                            .padding(.leading, 64)
                    }
                }
            }

            Rectangle()
                .fill(FPColor.iOS.borderSoft)
                .frame(height: 1)
                .padding(.top, 8)

            Button {
                dismiss()
                onAddAccount()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus")
                        .fpFont(size: 17, weight: .bold)
                        .foregroundStyle(FPColor.iOS.accentText)
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                    Text("accounts.add", bundle: .main)
                        .fpFont(size: 16, weight: .semibold)
                        .foregroundStyle(FPColor.iOS.accentText)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.iOS.bgElev)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(FPColor.iOS.bgElev)
    }

    @ViewBuilder
    private func accountRow(account: StoredAccount, isActive: Bool) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isActive ? FPColor.iOS.accent : FPColor.iOS.cardSoft)
                Image(systemName: "flame.fill")
                    .fpFont(size: 15, weight: .semibold)
                    .foregroundStyle(isActive ? FPColor.onAccent : FPColor.iOS.accentText)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(account.label)
                    .fpFont(size: 15, weight: .semibold)
                    .foregroundStyle(FPColor.iOS.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let zoneCount = account.cachedZoneCount {
                    Text(String(format: String(localized: "accounts.zoneCount",
                                               defaultValue: "%lld zones"), zoneCount))
                        .fpFont(size: 12, design: .monospaced)
                        .foregroundStyle(FPColor.iOS.muted)
                }
            }
            Spacer()
            if isActive {
                Image(systemName: "checkmark")
                    .fpFont(size: 15, weight: .bold)
                    .foregroundStyle(FPColor.iOS.accentText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

// Safe optional extension — if `StoredAccount` doesn't have cachedZoneCount
// yet, this returns nil without breaking the build.
private extension StoredAccount {
    var cachedZoneCount: Int? {
        let mirror = Mirror(reflecting: self)
        for child in mirror.children where child.label == "cachedZoneCount" {
            return child.value as? Int
        }
        return nil
    }
}
#endif
