import SwiftUI

/// Single row in the permissions card — ✓ circle + mono permission name + description.
/// Port of `PermissionRow` in `project/handoff/mac-mock5.jsx`.
struct PermissionRow: View {
    let name: String
    let description: LocalizedStringResource
    var granted: Bool = true

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill((granted ? FPColor.ok : FPColor.textMutedDim).opacity(0.13))
                    .frame(width: 18, height: 18)
                Image(systemName: granted ? "checkmark" : "minus")
                    .font(.scaled(size: 10, weight: .bold))
                    .foregroundStyle(granted ? FPColor.ok : FPColor.textMutedDim)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.scaled(size: 12.5, design: .monospaced))
                    .foregroundStyle(FPColor.text)
                Text(description)
                    .font(.scaled(size: 11))
                    .foregroundStyle(FPColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

/// Full permission card: title label + 3 rows + "Minimum privilege" callout.
/// Port of the right column in `mac-mock5.jsx`.
struct PermissionCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MonoTag(text: String(localized: "mac.perm.required",
                                 defaultValue: "Required permissions"),
                    size: 10, color: FPColor.textMutedDim, prefix: nil)
                .padding(.bottom, 10)

            VStack(spacing: 0) {
                PermissionRow(name: "Zone · Read",
                              description: "mac.perm.zoneRead.desc")
                Divider().background(FPColor.borderSoft)
                PermissionRow(name: "Zone · Cache Purge",
                              description: "mac.perm.cachePurge.desc")
                Divider().background(FPColor.borderSoft)
                PermissionRow(name: "Account · Read",
                              description: "mac.perm.accountRead.desc")
            }
            .padding(4)
            .background(FPColor.panel)
            .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )

            minimumPrivilegeCallout
                .padding(.top, 12)
        }
    }

    private var minimumPrivilegeCallout: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(String(localized: "mac.perm.minimum.label", defaultValue: "Minimum privilege."))
                .font(.scaled(size: 11.5, weight: .semibold))
                .foregroundStyle(FPColor.ok)
            Text("mac.perm.minimum", bundle: .main)
                .font(.scaled(size: 11.5))
                .foregroundStyle(FPColor.textDim)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.ok.opacity(0.055), in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                .strokeBorder(FPColor.ok.opacity(0.2), lineWidth: 1)
        )
    }
}

#Preview {
    PermissionCard()
        .frame(width: 360)
        .padding(24)
        .background(FPColor.bg)
}
