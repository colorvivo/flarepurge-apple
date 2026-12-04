import SwiftUI
import CloudflareKit

struct ZoneRow: View {
    let zone: Zone
    let showsAccountName: Bool
    let isFavorite: Bool
    let onToggleFavorite: () -> Void

    init(
        zone: Zone,
        showsAccountName: Bool = false,
        isFavorite: Bool,
        onToggleFavorite: @escaping () -> Void
    ) {
        self.zone = zone
        self.showsAccountName = showsAccountName
        self.isFavorite = isFavorite
        self.onToggleFavorite = onToggleFavorite
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.15))
                    .frame(width: 30, height: 30)
                Image(systemName: "globe")
                    .fpFont(size: 13, weight: .semibold)
                    .foregroundStyle(statusColor)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(zone.name)
                    .font(.body.weight(isFavorite ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(ZoneStatusLabel.localized(zone.status))
                        .font(.caption)
                        .foregroundStyle(statusColor)
                    DevelopmentModeBadge(zone: zone)
                    if showsAccountName, let accountName = zone.accountName {
                        Text("·")
                            .foregroundStyle(.tertiary)
                            .font(.caption)
                        Text(accountName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            Button(action: onToggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .fpFont(size: 15, weight: .semibold)
                    .foregroundStyle(isFavorite ? FPColor.accentText : Color.secondary)
                    .symbolEffect(.bounce, value: isFavorite)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.fpFocusRing)
            .accessibilityLabel(
                isFavorite
                    ? Text("zoneRow.a11y.removeFavorite", bundle: .main)
                    : Text("zoneRow.a11y.addFavorite", bundle: .main)
            )
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(accessibilityText))
        // The combined element swallows the star button: say whether the
        // zone is a favorite and offer the toggle as an action.
        .accessibilityValue(isFavorite ? Text("favorites.a11y.value", bundle: .main) : Text(verbatim: ""))
        .accessibilityAction(named: isFavorite
            ? Text("zoneRow.a11y.removeFavorite", bundle: .main)
            : Text("zoneRow.a11y.addFavorite", bundle: .main)) {
            onToggleFavorite()
        }
    }

    /// The row's label replaces the children's, so it carries the
    /// Development Mode badge too.
    private var accessibilityText: String {
        let base = String(
            localized: "a11y.zoneRow",
            defaultValue: "\(zone.name), status \(ZoneStatusLabel.localized(zone.status))"
        )
        guard let seconds = zone.developmentModeRemaining() else { return base }
        return base + ". " + DevelopmentModeText.accessibilityLabel(remaining: seconds)
    }

    private var statusColor: Color {
        zone.isActive ? FPColor.ok : FPColor.warn
    }
}
