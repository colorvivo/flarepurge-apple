import SwiftUI
import CloudflareKit

/// A URL to purge, with the zone it belongs to (R1).
struct URLPurgeRequest: Identifiable, Equatable {
    let id = UUID()
    let zone: Zone
    let url: String
}

/// Shown above the zone list when the search holds a URL: the zone it
/// belongs to (matched locally on the zone names), with buttons to open it
/// or to purge just that URL. When the zone is in another saved account it
/// offers to switch; when no zone matches, it says so.
struct ZoneURLMatchCard: View {
    let match: ZoneListViewModel.URLMatch
    let url: String
    /// Opens the zone. `nil`: the open button is a navigation link (iPhone).
    var onOpen: ((Zone) -> Void)?
    let onPurgeURL: (Zone) -> Void
    let onSwitchAccount: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch match {
            case .here(let zone):
                header(icon: "link", text: String(format: String(localized: "urlMatch.found",
                                                                defaultValue: "This URL belongs to %@"),
                                                  zone.name),
                       detail: zone.accountName)
                buttons(zone: zone)
            case .otherAccount(let zone, let accountID, let label):
                header(icon: "person.crop.circle.badge.questionmark",
                       text: String(format: String(localized: "urlMatch.otherAccount",
                                                   defaultValue: "This URL belongs to %1$@, in the account “%2$@”."),
                                    zone.name, label),
                       detail: nil)
                Button {
                    onSwitchAccount(accountID)
                } label: {
                    Text(String(format: String(localized: "urlMatch.switch",
                                               defaultValue: "Switch to “%@”"), label))
                        .frame(minHeight: Self.minTarget)
                }
                .buttonStyle(.bordered)
            case .none(let host):
                header(icon: "questionmark.circle",
                       text: String(format: String(localized: "urlMatch.none",
                                                   defaultValue: "No zone in your accounts matches %@."),
                                    host),
                       detail: nil)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }

    /// 44 pt touch targets on iPhone and iPad; regular buttons on Mac.
    private static var minTarget: CGFloat {
        #if os(iOS)
        44
        #else
        24
        #endif
    }

    private func header(icon: String, text: String, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(FPColor.accentText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: url)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func buttons(zone: Zone) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { openButton(zone: zone); purgeButton(zone: zone) }
            VStack(alignment: .leading, spacing: 8) { openButton(zone: zone); purgeButton(zone: zone) }
        }
    }

    @ViewBuilder
    private func openButton(zone: Zone) -> some View {
        let label = Text("urlMatch.open", bundle: .main).frame(minHeight: Self.minTarget)
        if let onOpen {
            Button { onOpen(zone) } label: { label }
                .buttonStyle(.bordered)
        } else {
            NavigationLink(value: zone) { label }
                .buttonStyle(.bordered)
        }
    }

    private func purgeButton(zone: Zone) -> some View {
        Button { onPurgeURL(zone) } label: {
            Label {
                Text("urlMatch.purgeURL", bundle: .main)
            } icon: {
                Image(systemName: "flame.fill")
            }
            .frame(minHeight: Self.minTarget)
        }
        .buttonStyle(.fpBrand)
    }
}

extension PurgeFeedback {
    /// The result of a selective purge started outside the zone detail
    /// (the URL found from the search); `nil` when it was cancelled.
    static func selective(_ outcome: SelectivePurgeOutcome, zone: Zone) -> PurgeFeedback? {
        switch outcome {
        case .cancelled:
            return nil
        case .success(_, let count):
            let base = String(localized: "mac.purge.toast.selective", defaultValue: "Selective cache purged")
            return PurgeFeedback(kind: .success, message: "\(zone.name) · \(base) · \(count)")
        case .failure(let message):
            return PurgeFeedback(kind: .failure, message: message)
        }
    }
}
