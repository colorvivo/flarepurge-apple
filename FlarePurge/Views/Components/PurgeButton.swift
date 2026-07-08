import SwiftUI

struct PurgeButton: View {
    enum Size {
        case compact
        case large
    }

    let size: Size
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource?
    let accessibilityLabel: String
    let isDestructive: Bool
    let action: () -> Void

    init(
        size: Size = .compact,
        title: LocalizedStringResource,
        subtitle: LocalizedStringResource? = nil,
        accessibilityLabel: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) {
        self.size = size
        self.title = title
        self.subtitle = subtitle
        self.accessibilityLabel = accessibilityLabel
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: isDestructive ? "flame.fill" : "target")
                    .font(size == .large ? .title2 : .body)
                    .foregroundStyle(isDestructive ? FPColor.accent : Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(size == .large ? .headline : .subheadline.weight(.semibold))
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(size == .large ? 16 : 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isDestructive ? [.isButton] : [.isButton])
    }
}
