import SwiftUI

/// Prominent button on the brand orange fill with a near-black label.
///
/// Replaces `.buttonStyle(.borderedProminent)` wherever the app tint would
/// paint it orange: the system style draws a white label, which is only
/// 2.65:1 on #F38020. Here the fill is `FPColor.accent` and the label
/// `FPColor.onAccent` (6.56:1; 7.92:1 with Increase Contrast).
struct FPBrandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FPBrandButtonBody(configuration: configuration)
    }
}

private struct FPBrandButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    private var isLarge: Bool { controlSize == .large || controlSize == .extraLarge }

    private var verticalPadding: CGFloat {
        switch controlSize {
        case .mini, .small: return 4
        case .large, .extraLarge:
            #if os(iOS)
            return 15
            #else
            return 10
            #endif
        default: return 7
        }
    }

    private var cornerRadius: CGFloat {
        #if os(iOS)
        // Match the system bordered buttons next to it: capsules from iOS 26.
        if #available(iOS 26, *) { return 999 }
        return isLarge ? 12 : 8
        #else
        return isLarge ? FPRadius.md : FPRadius.sm
        #endif
    }

    var body: some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(isEnabled ? FPColor.onAccent : FPColor.textTertiary)
            .padding(.horizontal, 14)
            .padding(.vertical, verticalPadding)
            .background(
                isEnabled ? AnyShapeStyle(FPColor.accent) : AnyShapeStyle(FPColor.textTertiary.opacity(0.2)),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                if configuration.isPressed {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.black.opacity(0.12))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension ButtonStyle where Self == FPBrandButtonStyle {
    /// Brand orange fill with a near-black label. Use instead of
    /// `.borderedProminent` for orange call-to-action buttons.
    static var fpBrand: FPBrandButtonStyle { FPBrandButtonStyle() }
}
