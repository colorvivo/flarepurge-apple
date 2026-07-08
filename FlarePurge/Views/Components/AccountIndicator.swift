import SwiftUI
import CloudflareKit

struct AccountIndicator: View {
    let account: StoredAccount
    let onTap: (() -> Void)?

    init(account: StoredAccount, onTap: (() -> Void)? = nil) {
        self.account = account
        self.onTap = onTap
    }

    var body: some View {
        Button(action: { onTap?() }) {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.fill")
                    .foregroundStyle(.tint)
                Text(account.label)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                if onTap != nil {
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(onTap == nil)
        .accessibilityLabel(Text(String(localized: "a11y.accountIndicator", defaultValue: "Active account: \(account.label)")))
    }
}
