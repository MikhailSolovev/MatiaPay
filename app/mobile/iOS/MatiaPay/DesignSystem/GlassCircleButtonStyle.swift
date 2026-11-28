import SwiftUI

/// Round glass button. Give the button a title and an icon; only the icon is drawn, the title is what VoiceOver reads:
/// `Button("Close", systemImage: "xmark") { ... }.buttonStyle(.glassCircle(.dark))`.
struct GlassCircleButtonStyle: ButtonStyle {
    /// 46 for navigation buttons, 78 for keypad keys.
    var diameter: CGFloat = 46
    /// nil draws no glass: the "." and backspace keys of the keypad.
    var glass: AppGlass? = .regular

    func makeBody(configuration: Configuration) -> some View {
        let isKey = diameter > 46
        let label = configuration.label
            .labelStyle(CircleIconLabelStyle(side: isKey ? 28 : 24))
            // Fixed size: the circle does not grow with Dynamic Type, so the digit must not either.
            .font(.custom(AppFont.regular.rawValue, fixedSize: 32))
            .foregroundStyle(glass == .dark ? Color.white : Color.ink)
            .frame(width: diameter, height: diameter)
            .contentShape(.circle)
        if let glass {
            label.appGlass(glass, in: .circle, interactive: true)
        } else {
            label.opacity(configuration.isPressed ? 0.4 : 1)
        }
    }
}

extension ButtonStyle where Self == GlassCircleButtonStyle {
    /// 46 pt navigation button on light glass.
    static var glassCircle: GlassCircleButtonStyle { GlassCircleButtonStyle() }

    /// 46 pt navigation button; `.dark` on camera screens.
    static func glassCircle(_ glass: AppGlass) -> GlassCircleButtonStyle {
        GlassCircleButtonStyle(glass: glass)
    }

    /// 78 pt keypad key showing its title ("1") or its icon (backspace).
    static var keypadKey: GlassCircleButtonStyle { GlassCircleButtonStyle(diameter: 78) }

    /// 78 pt keypad key with no glass ("." and backspace).
    static var keypadKeyPlain: GlassCircleButtonStyle { GlassCircleButtonStyle(diameter: 78, glass: nil) }
}

/// Icon only, in the design's icon box; the title stays as the accessibility label.
private struct CircleIconLabelStyle: LabelStyle {
    let side: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.iconBox(side)
        }
        .labelStyle(.iconOnly)
    }
}
