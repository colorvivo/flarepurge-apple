#if os(macOS)
import SwiftUI

/// About window — ported 1:1 from `project/handoff/mac-mock6.jsx`.
/// Width 520, card on bgChrome with traffic-lights-only title bar,
/// hero with accent glow, 6-row spec grid, publisher, links row,
/// and footer with Cloudflare disclaimer.
struct CustomAboutView: View {
    /// Value of the "Price" line, from the linked edition
    /// (`Edition.aboutPriceLabel()`).
    let priceLabel: String

    var body: some View {
        VStack(spacing: 0) {
            // Hero
            hero
                .padding(.horizontal, 36)
                .padding(.top, 40)
                .padding(.bottom, 28)

            Divider().background(FPColor.border)

            // Spec grid
            specGrid
                .padding(.horizontal, 28)
                .padding(.vertical, 6)

            Divider().background(FPColor.border)

            // Publisher
            publisher
                .padding(.horizontal, 28)
                .padding(.vertical, 16)

            Divider().background(FPColor.border)

            // Links
            links
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .padding(.bottom, 18)
                .background(Color.black.opacity(0.20))

            Divider().background(FPColor.border)

            // Footer
            footer
                .padding(.horizontal, 28)
                .padding(.vertical, 10)
        }
        .frame(width: 520)
        .background(FPColor.bgChrome)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.05), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.6), radius: 30, x: 0, y: 30)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 0) {
            Image("AppIconPreview")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 112, height: 112)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: FPColor.accent.opacity(0.3), radius: 15, x: 0, y: 10)

            HStack(spacing: 0) {
                Text("Flare")
                    // Wordmark (logotype): keeps the brand orange.
                    .foregroundStyle(FPColor.accent)
                Text("Purge")
                    .foregroundStyle(FPColor.text)
            }
            .fpFont(size: 24, weight: .semibold)
            .tracking(-0.48)
            // A logotype: "Flare" stays on the left in right-to-left languages.
            .environment(\.layoutDirection, .leftToRight)
            .padding(.top, 22)
            .padding(.bottom, 4)

            Text(Bundle.main.displayVersion + " · macOS 14+")
                .fpFont(size: 12, design: .monospaced)
                .tracking(0.48)
                .foregroundStyle(FPColor.textMuted)
                .textSelection(.enabled)

            Text("about.description", bundle: .main)
                .fpFont(size: 13)
                .foregroundStyle(FPColor.textDim)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Spec grid

    private var specGrid: some View {
        VStack(spacing: 0) {
            SpecRow(label: String(localized: "mac.about.spec.builtWith", defaultValue: "Built with"),
                    value: .plain(String(localized: "mac.about.spec.builtWith.value", defaultValue: "SwiftUI · native Apple stack")), first: true)
            SpecRow(label: String(localized: "mac.about.spec.backend", defaultValue: "Backend"),
                    value: .checked(String(localized: "mac.about.spec.backend.value", defaultValue: "None. Direct to api.cloudflare.com")))
            SpecRow(label: String(localized: "mac.about.spec.tracking", defaultValue: "Tracking"),
                    value: .checked(String(localized: "mac.about.spec.tracking.value", defaultValue: "None. Data Not Collected.")))
            SpecRow(label: String(localized: "mac.about.spec.tokenStorage", defaultValue: "Token storage"),
                    value: .checked(String(localized: "mac.about.spec.tokenStorage.value", defaultValue: "Keychain · device-local")))
            SpecRow(label: String(localized: "mac.about.spec.languages", defaultValue: "Languages"),
                    value: .plain(String(localized: "mac.about.spec.languages.value", defaultValue: "21 · localized from day one")))
            SpecRow(label: String(localized: "mac.about.spec.price", defaultValue: "Price"),
                    value: .accent(priceLabel))
        }
    }

    // MARK: - Publisher

    private var publisher: some View {
        VStack(alignment: .leading, spacing: 6) {
            MonoTag(text: String(localized: "mac.about.publishedBy",
                                 defaultValue: "Published by"),
                    prefix: nil)
            Text("Color Vivo Internet, SL")
                .fpFont(size: 13, weight: .medium)
                .foregroundStyle(FPColor.text)
                .padding(.top, 0)
            Text("mac.about.madeWith", bundle: .main)
                .fpFont(size: 11)
                .foregroundStyle(FPColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Links

    private var links: some View {
        HStack(spacing: 18) {
            aboutLink("prefs.about.website", url: "https://flarepurge.com")
            aboutLink("about.privacy", url: "https://flarepurge.com/privacy.html")
            aboutLink("about.terms", url: "https://flarepurge.com/terms.html")
            aboutLink("prefs.about.support", url: "https://flarepurge.com")
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func aboutLink(_ key: LocalizedStringResource, url: String) -> some View {
        if let u = URL(string: url) {
            Link(destination: u) {
                Text(key)
                    .fpFont(size: 12, weight: .medium)
                    .foregroundStyle(FPColor.accentText)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text("© 2026 COLOR VIVO INTERNET, SL")
            Spacer()
            Text("mac.about.disclaimer", bundle: .main)
                .textCase(.uppercase)
        }
        .fpFont(size: 10, weight: .medium, design: .monospaced)
        .tracking(0.8)
        .foregroundStyle(FPColor.textMutedDim)
    }
}

// MARK: - Spec row

private enum SpecValue {
    case plain(String)
    case checked(String)
    case accent(String)
}

private struct SpecRow: View {
    let label: String
    let value: SpecValue
    var first: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label.uppercased())
                .fpFont(size: 10.5, weight: .semibold, design: .monospaced)
                .tracking(0.84)
                .foregroundStyle(FPColor.textMutedDim)
                .frame(width: 130, alignment: .leading)
                .padding(.top, 2)

            valueView
                .fpFont(size: 12.5)
                .foregroundStyle(FPColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .top) {
            if !first {
                Rectangle()
                    .fill(FPColor.borderSoft)
                    .frame(height: 1)
            }
        }
    }

    @ViewBuilder
    private var valueView: some View {
        switch value {
        case .plain(let s):
            Text(s)
        case .checked(let s):
            HStack(spacing: 6) {
                Text("✓").foregroundStyle(FPColor.ok)
                Text(s)
            }
        case .accent(let s):
            Text(s).foregroundStyle(FPColor.accentText)
        }
    }
}

#Preview {
    CustomAboutView(priceLabel: String(localized: "mac.about.spec.price.value",
                                       defaultValue: "$0.00 · no IAP · no account"))
        .padding(32)
        .background(FPColor.bg)
}
#endif
