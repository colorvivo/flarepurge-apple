import SwiftUI

/// Mono uppercase label with tracking, matching `MonoTag` in
/// `project/handoff/mac-shared.jsx`. Default matches the JSX default
/// (`size: 11`, `color: MAC.muted`, `upper: true`).
struct MonoTag: View {
    let text: String
    var size: CGFloat = 11
    var weight: Font.Weight = .medium
    var color: Color = FPColor.textMuted
    var upper: Bool = true
    var prefix: String? = "§"

    var body: some View {
        HStack(spacing: 6) {
            if let prefix {
                Text(prefix)
                    .font(.system(size: size, weight: weight, design: .monospaced))
                    .foregroundStyle(color.opacity(0.7))
            }
            Text(upper ? text.uppercased() : text)
                .font(.system(size: size, weight: weight, design: .monospaced))
                .tracking(upper ? 0.1 * size : 0.02 * size)
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Dot indicator with optional outer glow ring (JSX: `boxShadow: 0 0 0 3px ${c}22`).
struct FPDot: View {
    var color: Color = FPColor.ok
    var size: CGFloat = 6
    var glow: Bool = true

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(
                glow ? Circle()
                    .strokeBorder(color.opacity(0.13), lineWidth: 3)
                    .frame(width: size + 6, height: size + 6) : nil
            )
            .frame(width: size + (glow ? 6 : 0), height: size + (glow ? 6 : 0))
    }
}

/// Capsule status pill with inner dot + uppercase mono label.
/// Port of `StatusPill` in `mac-shared.jsx`.
struct FPStatusPill: View {
    var color: Color = FPColor.ok
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.10), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        MonoTag(text: "Zone")
        MonoTag(text: "Required Permissions", prefix: nil)
        MonoTag(text: "Section Label", size: 10, color: FPColor.textMutedDim, prefix: nil)
        HStack(spacing: 10) {
            FPDot()
            FPDot(color: FPColor.accent)
            FPDot(color: FPColor.warn)
            FPDot(color: FPColor.err, glow: false)
        }
        HStack(spacing: 10) {
            FPStatusPill(label: "Active")
            FPStatusPill(color: FPColor.warn, label: "Paused")
            FPStatusPill(color: FPColor.err, label: "Invalid")
            FPStatusPill(color: FPColor.accent, label: "Favorite")
        }
    }
    .padding(24)
    .background(FPColor.bg)
}
