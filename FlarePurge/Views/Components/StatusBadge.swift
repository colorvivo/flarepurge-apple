import SwiftUI

struct StatusBadge: View {
    enum Style {
        case success
        case warning
        case error
        case info

        var color: Color {
            switch self {
            case .success: return FPColor.ok
            case .warning: return FPColor.warn
            case .error: return FPColor.err
            case .info: return FPColor.info
            }
        }

        var systemImage: String {
            switch self {
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.octagon.fill"
            case .info: return "info.circle.fill"
            }
        }
    }

    let style: Style
    let text: LocalizedStringResource

    var body: some View {
        Label {
            Text(text)
                .font(.caption.weight(.medium))
        } icon: {
            Image(systemName: style.systemImage)
                .foregroundStyle(style.color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(style.color.opacity(0.12), in: Capsule())
        .foregroundStyle(.primary)
    }
}
