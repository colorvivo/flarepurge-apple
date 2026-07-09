#if os(macOS)
import SwiftUI

/// Port of `ApiKeyField` in `project/handoff/mac-mock5.jsx`.
/// Mono label + optional hint on top row, panel-soft input below.
/// Supports secure entry (token) and plain text (label). Warn tint
/// activated when the hint signals a problem.
struct ApiKeyField<Input: View>: View {
    let label: String
    var hint: String?
    var warn: Bool = false
    @ViewBuilder let input: () -> Input

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                MonoTag(text: label, size: 10, color: FPColor.textMutedDim, prefix: nil)
                Spacer()
                if let hint {
                    Text(hint)
                        .font(.scaled(size: 10.5))
                        .foregroundStyle(warn ? FPColor.warn : FPColor.textMuted)
                }
            }
            input()
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(warn ? FPColor.warn.opacity(0.33) : FPColor.border, lineWidth: 1)
                )
        }
    }
}

/// Convenience: plain-text field inside an ApiKeyField wrapper.
struct ApiKeyTextField: View {
    let label: String
    var hint: String?
    let placeholder: String
    @Binding var value: String

    var body: some View {
        ApiKeyField(label: label, hint: hint) {
            TextField(placeholder, text: $value)
                .textFieldStyle(.plain)
                .font(.scaled(size: 12.5))
                .foregroundStyle(FPColor.text)
        }
    }
}

/// Convenience: secure + reveal toggle inside an ApiKeyField wrapper.
struct ApiKeyTokenField: View {
    let label: String
    var hint: String? = "verified against /user/tokens/verify"
    let placeholder: String
    @Binding var token: String
    @State private var reveal = false

    var body: some View {
        ApiKeyField(label: label, hint: hint) {
            HStack(spacing: 8) {
                Group {
                    if reveal {
                        TextField(placeholder, text: $token)
                    } else {
                        SecureField(placeholder, text: $token)
                    }
                }
                .textFieldStyle(.plain)
                .font(.scaled(size: 12.5, design: .monospaced))
                .foregroundStyle(FPColor.text)

                Button {
                    reveal.toggle()
                } label: {
                    Image(systemName: reveal ? "eye.slash" : "eye")
                        .foregroundStyle(FPColor.textMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(String(localized: "a11y.toggleReveal",
                                                defaultValue: "Toggle token visibility")))
            }
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        ApiKeyTextField(
            label: "label",
            placeholder: "e.g. Acme Corp",
            value: .constant("")
        )
        ApiKeyTokenField(
            label: "api token",
            placeholder: "wT••••••••••••••••••",
            token: .constant("abc_123456789_9f3e")
        )
    }
    .padding(24)
    .background(FPColor.bg)
    .frame(width: 480)
}
#endif
