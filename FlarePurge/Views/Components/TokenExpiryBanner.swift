import SwiftUI

/// Warns when the active token expires within two weeks (Cloudflare reports
/// `expires_on` for tokens created with an end date), with a link to create a
/// new one. Free; shown above the zone list.
struct TokenExpiryBanner: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if let days = appState.activeTokenDaysLeft(), let label = appState.activeAccount?.label {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "clock.badge.exclamationmark")
                    .foregroundStyle(FPColor.warn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(days == 0
                         ? String(format: String(localized: "token.expiry.today",
                                                 defaultValue: "The token of “%@” expires today."), label)
                         : String(format: String(localized: "token.expiry.days",
                                                 defaultValue: "The token of “%1$@” expires in %2$lld days."),
                                  label, days))
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Link(destination: Constants.ExternalLinks.cloudflareTokenTemplate) {
                        Text("token.expiry.action", bundle: .main)
                            .font(.footnote)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(FPColor.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }
}
