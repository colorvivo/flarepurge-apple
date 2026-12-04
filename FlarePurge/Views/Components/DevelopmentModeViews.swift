import SwiftUI
import CloudflareKit

/// Development Mode as the app shows it. While it is on, Cloudflare
/// bypasses the zone's cache (it doesn't purge it) for up to three hours,
/// so a purge changes nothing visible until it ends:
/// https://developers.cloudflare.com/cache/reference/development-mode/
/// The time comes with the zone (`development_mode`, read with Zone Read):
/// no extra request and no extra permission.
enum DevelopmentModeText {
    /// "2 hr, 10 min", "1 min": whole minutes, rounded up, so the last
    /// minute never reads as "0 min".
    static func remaining(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    static func title(remaining seconds: TimeInterval) -> String {
        String(format: String(localized: "devMode.title",
                              defaultValue: "Development Mode on · %@ left"),
               remaining(seconds))
    }

    static func accessibilityLabel(remaining seconds: TimeInterval) -> String {
        String(format: String(localized: "devMode.badge.a11y",
                              defaultValue: "Development Mode on, %@ left. The cache is bypassed."),
               remaining(seconds))
    }
}

/// Small badge for zone rows: icon and text (never color alone), with the
/// time left for screen readers. Nothing when Development Mode is off.
struct DevelopmentModeBadge: View {
    let zone: Zone
    /// `.increased` on a selected row: the badge turns white there, as the
    /// row's text does, instead of orange on the selection color.
    /// https://developer.apple.com/documentation/swiftui/environmentvalues/backgroundprominence.md
    @Environment(\.backgroundProminence) private var prominence

    private var tint: Color { prominence == .increased ? .white : FPColor.warn }

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let seconds = zone.developmentModeRemaining(now: context.date) {
                HStack(spacing: 3) {
                    Image(systemName: "hammer.fill")
                        .imageScale(.small)
                    Text("devMode.badge", bundle: .main)
                        .lineLimit(1)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(tint.opacity(0.14), in: Capsule())
                .overlay(Capsule().strokeBorder(tint.opacity(0.4), lineWidth: 0.5))
                .help(DevelopmentModeText.title(remaining: seconds))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DevelopmentModeText.accessibilityLabel(remaining: seconds))
            }
        }
    }
}

/// The explanation in the zone detail: how long is left and why a purge
/// won't show until it ends. Nothing when Development Mode is off.
struct DevelopmentModeNotice: View {
    let zone: Zone

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let seconds = zone.developmentModeRemaining(now: context.date) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "hammer.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(FPColor.warn)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(DevelopmentModeText.title(remaining: seconds))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("devMode.body", bundle: .main)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(FPColor.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(FPColor.warn.opacity(0.35), lineWidth: 1)
                )
                .accessibilityElement(children: .combine)
            }
        }
    }
}
