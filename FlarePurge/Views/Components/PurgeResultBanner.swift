import SwiftUI

/// Result of a purge shown to the user. The kind drives the icon and color,
/// so a failure never wears the green check (UX audit 2026-12, U-11).
struct PurgeFeedback: Identifiable, Equatable {
    enum Kind: Equatable {
        case success
        case partial
        case failure
    }

    let id = UUID()
    let kind: Kind
    let message: String

    var systemImage: String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .partial: return "exclamationmark.triangle.fill"
        case .failure: return "xmark.octagon.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .success: return FPColor.ok
        case .partial: return FPColor.warn
        case .failure: return FPColor.err
        }
    }

    /// Builds the summary of a bulk run ("8 purged · 1 failed").
    static func bulk(succeeded: Int, failed: Int) -> PurgeFeedback {
        let message = String(
            localized: "purge.toast.bulk",
            defaultValue: "\(succeeded) purged · \(failed) failed"
        )
        let kind: Kind = failed == 0 ? .success : (succeeded == 0 ? .failure : .partial)
        return PurgeFeedback(kind: kind, message: message)
    }
}

/// Result banner that stays until the user closes it or starts something else.
/// The HIG asks to minimize time-boxed interface elements: a result that fades
/// after 3 s is easy to miss, and it is the only proof the purge happened.
struct PurgeResultBanner: View {
    let feedback: PurgeFeedback
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: feedback.systemImage)
                .foregroundStyle(feedback.tint)
                .accessibilityHidden(true)
            Text(feedback.message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("a11y.dismissResult", bundle: .main))
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(feedback.tint.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.15), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
