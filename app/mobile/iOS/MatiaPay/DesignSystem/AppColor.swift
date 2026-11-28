import SwiftUI

extension Color {
    /// `0xRRGGBB` in sRGB. Bits above the low 24 are ignored.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Brand tokens (design/brand/README.md) plus the extra values the screens use.
/// Declared on `ShapeStyle` so that both `Color.ink` and `.foregroundStyle(.ink)` compile.
///
/// Do not add a colour set with one of these names to Assets.xcassets (and keep AccentColor without a value):
/// the generated asset symbols would redeclare the token and break the build.
extension ShapeStyle where Self == Color {
    // Accent. `accent` is for graphics only, never text.
    static var accent: Color { Color(hex: 0xFF5000) }
    static var accentButton: Color { Color(hex: 0xD24200) }
    static var accentText: Color { Color(hex: 0xC43C00) }
    static var accentOnDark: Color { Color(hex: 0xFF7A33) }
    /// Icon tiles and popup icon circles.
    static var accentTint: Color { Color(hex: 0xFF5000, opacity: 0.10) }
    /// Progress and spinner tracks on light screens.
    static var accentTrack: Color { Color(hex: 0xFFE3D6) }

    // Surfaces. `appBackground` is the brand "Background": `.background` alone is SwiftUI's own style.
    static var appBackground: Color { Color(hex: 0xF2F5FA) }
    static var surface: Color { Color(hex: 0xFFFFFF) }
    static var cameraBackground: Color { Color(hex: 0x1C1E21) }
    static var illustrationDark: Color { Color(hex: 0x171C26) }

    // Text and icons.
    static var ink: Color { Color(hex: 0x121416) }
    static var inkSecondary: Color { Color(hex: 0x62666B) }
    static var onDarkSecondary: Color { Color(hex: 0xFFFFFF, opacity: 0.75) }
    static var tabInactive: Color { Color(hex: 0x38414A) }
    static var disabledLabel: Color { Color(hex: 0x121416, opacity: 0.30) }

    // Status.
    static var success: Color { Color(hex: 0x16A34A) }
    /// Full-screen background of the Paid screen (m05).
    static var successScreen: Color { Color(hex: 0x15803D) }
    /// "Paid" chip text.
    static var successText: Color { Color(hex: 0x166534) }
    static var successOnDark: Color { Color(hex: 0x4ADE80) }
    static var error: Color { Color(hex: 0xDC2626) }
    /// "Declined" chip text.
    static var errorText: Color { Color(hex: 0xB91C1C) }
    static var neutralChipText: Color { Color(hex: 0x3A3A3A) }

    // Lines, fills, overlays.
    static var divider: Color { Color(hex: 0x121416, opacity: 0.10) }
    static var disabledFill: Color { Color(hex: 0x767680, opacity: 0.14) }
    static var ringTrackOnDark: Color { Color(hex: 0x4A4D51) }
    /// Dim layer behind popups.
    static var scrim: Color { Color(hex: 0x0A1216, opacity: 0.28) }
    /// Dark area outside the face oval / ID frame on camera screens.
    static var cameraDimmer: Color { Color(hex: 0x06090C, opacity: 0.50) }
}
