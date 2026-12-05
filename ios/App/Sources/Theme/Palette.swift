import SwiftUI
import UIKit

/// Design tokens from the canvas (docs/08-flows-pages.md §7.3). Each colour has a light and a dark value.
/// Coral only ever means "weak / needs attention / recording".
enum Palette {
    static let paper = Color(light: 0xF7F5F0, dark: 0x0E0F12)
    static let ink = Color(light: 0x111214, dark: 0xF4F1EA)
    static let ink2 = Color(light: 0x3A3B40, dark: 0xC9C6BF)
    static let sub = Color(light: 0x6B6D73, dark: 0x9A9DA5)
    static let faint = Color(light: 0x8A8C92, dark: 0x6E717A)
    static let ring = Color(light: 0xC9C4B8, dark: 0x4A4C53)
    static let coral = Color(light: 0xE8553A, dark: 0xFF6B4A)
    static let coralText = Color(light: 0xC8452E, dark: 0xFF8A70)
    static let green = Color(light: 0x2F7A4F, dark: 0x6FCF97)
    /// Partly there: a rubric point mentioned but not explained.
    static let amber = Color(light: 0xB7791F, dark: 0xF2B84B)
    static let mockBackground = Color(light: 0x0E0F12, dark: 0x1E2027)

    static let tint = Color(light: 0xE8553A, dark: 0xFF6B4A, lightAlpha: 0.13, darkAlpha: 0.16)
    static let mute = Color(light: 0x111214, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.09)
    static let chip = Color(light: 0x111214, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.07)
    static let line = Color(light: 0x111214, dark: 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.08)

    /// The two drifting lights behind every page: coral top right, blue on the left.
    static let glowCoral = Color(light: 0xF0785A, dark: 0xE8553A, lightAlpha: 0.42, darkAlpha: 0.40)
    static let glowBlue = Color(light: 0x6E8CC8, dark: 0x46608C, lightAlpha: 0.42, darkAlpha: 0.75)
}

extension Color {
    init(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark, alpha: darkAlpha) : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
