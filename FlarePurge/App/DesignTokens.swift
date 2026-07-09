import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Tokens ported from `project/handoff/FlarePurge Mac Spec.md §1` + iOS spec §1.1.
/// Every semantic token has a light and dark variant so the UI respects the
/// system appearance (or the picker in Settings). When a token reads the
/// same in both modes — brand accents and semantic colors — both hex values
/// are identical on purpose.
enum FPColor {
    // Surfaces — Mac spec §1.1 (dark) + matched light palette.
    static let bg           = Color.dyn(light: 0xF5F5F7, dark: 0x0B0D10)
    static let bgChrome     = Color.dyn(light: 0xFFFFFF, dark: 0x12151A)
    static let panel        = Color.dyn(light: 0xFFFFFF, dark: 0x181C22)
    static let panelSoft    = Color.dyn(light: 0xF7F7F9, dark: 0x1E232B)
    static let sidebar      = Color.dyn(light: 0xECECEE, dark: 0x0F1218)
    static let border       = Color.dyn(light: 0xD4D4D7, dark: 0x2A3039)
    static let borderSoft   = Color.dyn(light: 0xE5E5E7, dark: 0x22272E)

    // Type — spec §1.1
    static let text         = Color.dyn(light: 0x1C1C1E, dark: 0xE6E9EE)
    static let textDim      = Color.dyn(light: 0x3C3C43, dark: 0xB8BEC8)
    static let textMuted    = Color.dyn(light: 0x6B6B6E, dark: 0x7E8793)
    // light darkened 0xA0A0A2 → 0x6E6E73 for WCAG AA (2.6:1 → 5.1:1 on white).
    static let textMutedDim = Color.dyn(light: 0x6E6E73, dark: 0x5A6270)

    // Accent — brand orange reads the same in both modes.
    static let accent       = Color(hex: 0xF38020)
    static let accentHover  = Color(hex: 0xFF9233)
    static let accentHot    = Color(hex: 0xFF5C00)
    static let accentGlow   = Color.dyn(light: 0xF38020, dark: 0xF38020,
                                        lightAlpha: 0.12, darkAlpha: 0.25)

    // Semantic — dark variants are slightly brighter; light ones are darker
    // so contrast holds on white panels.
    static let ok           = Color.dyn(light: 0x248A5B, dark: 0x3FB77B)
    // light darkened 0xB88218 → 0x876000 for WCAG AA (3.4:1 → 5.7:1 on white).
    static let warn         = Color.dyn(light: 0x876000, dark: 0xE8B84E)
    static let err          = Color.dyn(light: 0xC2252A, dark: 0xE5484D)
    static let info         = Color.dyn(light: 0x2E6FB8, dark: 0x4A90E2)

    // Group palette — for account/group dots. Dark-optimized; the light
    // variants are about 12% darker so they don't glare on white.
    static let groupGreen   = Color.dyn(light: 0x2F9F68, dark: 0x3FB77B)
    static let groupBlue    = Color.dyn(light: 0x2E6FB8, dark: 0x4A90E2)
    static let groupPurple  = Color.dyn(light: 0x7A5CE5, dark: 0x9E77FF)
    static let groupPink    = Color.dyn(light: 0xC24F87, dark: 0xE56BA5)
    static let groupTeal    = Color.dyn(light: 0x1FA69A, dark: 0x35C4B8)

    // Backwards-compat aliases used by existing call sites.
    static let bgCanvas     = bg
    static let bgPanel      = panel
    static let bgPanelSoft  = panelSoft
    static let surface1     = panel
    static let accent2      = accentHover
    static let accentText   = Color.dyn(light: 0xC25C0F, dark: 0xFF9A4A)
    static let accentBorder = Color.dyn(light: 0xF38020, dark: 0xF38020,
                                        lightAlpha: 0.3, darkAlpha: 0.4)

    /// iOS-specific tokens — port of `project/handoff/FlarePurge iOS Spec.md §1.1`.
    /// Light uses iOS grouped-insets style (gray bg, white cards); dark uses
    /// OLED black bg + lifted cards. Do NOT mix with the Mac palette.
    enum iOS {
        static let bg         = Color.dyn(light: 0xF2F2F7, dark: 0x000000)
        static let bgElev     = Color.dyn(light: 0xFFFFFF, dark: 0x0E1014)
        static let card       = Color.dyn(light: 0xFFFFFF, dark: 0x1A1D23)
        static let cardSoft   = Color.dyn(light: 0xF2F2F7, dark: 0x14171C)
        static let border     = Color.dyn(light: 0xD1D1D6, dark: 0x2A2E36)
        static let borderSoft = Color.dyn(light: 0xE5E5EA, dark: 0x1F232A)
        static let text       = Color.dyn(light: 0x000000, dark: 0xFFFFFF)
        static let textDim    = Color.dyn(light: 0x3C3C43, dark: 0xC7CAD1)
        // light values darkened for WCAG AA on white cards:
        // muted 0x8E8E93 (3.3:1) → 0x6C6C71 (5.2:1); mutedDim 0xC7C7CC (1.7:1) → 0x6E6E73 (5.1:1).
        static let muted      = Color.dyn(light: 0x6C6C71, dark: 0x8A8F99)
        static let mutedDim   = Color.dyn(light: 0x6E6E73, dark: 0x5C6068)
        static let accent     = Color(hex: 0xF38020)
        static let accentHot  = Color(hex: 0xFF5C00)
        static let accentSoft = Color.dyn(light: 0xFFF1E3, dark: 0x2A1B0E)
        static let green      = Color.dyn(light: 0x248A3D, dark: 0x30D158)
        static let greenDim   = Color.dyn(light: 0xA9E1BA, dark: 0x1F6E3C)
        static let yellow     = Color.dyn(light: 0xB88B00, dark: 0xFFD60A)
        static let red        = Color.dyn(light: 0xC2332C, dark: 0xFF453A)
        static let blue       = Color.dyn(light: 0x2E6FB8, dark: 0x4E8CF0)
    }
}

/// iOS radii — spec §1.3. Different from Mac (Mac cards = 10, iOS cards = 18).
enum FPRadiusIOS {
    static let search: CGFloat = 14
    static let iconChip: CGFloat = 12
    static let card: CGFloat = 18
    static let container: CGFloat = 20
    static let pill: CGFloat = 999
}

private extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xff) / 255
        let g = Double((hex >> 8) & 0xff) / 255
        let b = Double(hex & 0xff) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// Builds a dynamic Color that resolves to `light` or `dark` depending on
    /// the current UITraitCollection / NSAppearance. Accepts per-mode alpha so
    /// glows/borders can fade differently (e.g. accent glow softer in light).
    static func dyn(light: UInt32, dark: UInt32,
                    lightAlpha: Double = 1.0, darkAlpha: Double = 1.0) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return UIColor(
                red: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255,
                alpha: CGFloat(alpha)
            )
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255,
                alpha: CGFloat(alpha)
            )
        }))
        #else
        return Color(hex: dark)
        #endif
    }
}

/// Radius scale — spec §1.4
enum FPRadius {
    static let xs: CGFloat = 4       // tiny inline tags, keyboard key chips
    static let sm: CGFloat = 6       // list row hover, small buttons
    static let md: CGFloat = 8       // cards inside cards, chips
    static let lg: CGFloat = 10      // primary panels and cards
    static let xl: CGFloat = 14      // top-level windows (About dialog)
    static let pill: CGFloat = 999
}

/// Spacing scale — spec §1.3 (4-pt base)
enum FPSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 10
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
    static let huge: CGFloat = 48
}

/// Typography — spec §1.2. System fonts (SF Pro Text / SF Pro Display / SF Mono).
/// Line-height 1.4 baseline. Letter-spacing: -0.025em on display/h1, -0.02em on h2/h3, 0 on body.
enum FPFont {
    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static let display = sans(30, weight: .semibold)
    static let h1 = sans(26, weight: .semibold)
    static let h2 = sans(22, weight: .semibold)
    static let h3 = sans(18, weight: .semibold)
    static let body = sans(13)
    static let bodyMed = sans(13, weight: .medium)
    static let small = sans(12)
    static let caption = sans(11)
    static let monoLabel = mono(10, weight: .medium)
    static let monoTag = mono(11, weight: .medium)
    static let monoData = mono(12)
}

extension Font {
    /// Dynamic-Type-scaling drop-in for `.system(size:weight:design:)`.
    ///
    /// The UI uses fixed point sizes throughout, and `.system(size:)` does NOT
    /// scale with the user's Dynamic Type setting — so accessibility sizes (up
    /// to AX5) were being ignored. `scaled(size:)` runs the point size through
    /// `UIFontMetrics` (anchored to `.body`), read at call time; SwiftUI
    /// re-evaluates `body` when Dynamic Type changes, so text tracks the
    /// setting. At the default size (`.large`) the multiplier is 1.0, so the
    /// design is pixel-identical until the user opts into larger text. macOS has
    /// no Dynamic Type, so the raw size is preserved there.
    ///
    /// The parameter labels mirror `.system(...)` exactly so call sites are a
    /// one-token swap (`.system(size:` → `.scaled(size:`).
    static func scaled(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        #if canImport(UIKit)
        let scaledSize = UIFontMetrics(forTextStyle: .body).scaledValue(for: size)
        return .system(size: scaledSize, weight: weight, design: design)
        #else
        return .system(size: size, weight: weight, design: design)
        #endif
    }
}
