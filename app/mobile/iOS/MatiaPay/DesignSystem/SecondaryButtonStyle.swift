import SwiftUI

/// The glass capsule next to a primary button: "View receipt", "This wasn't me", "Enter details manually".
struct SecondaryButtonStyle: ButtonStyle {
    enum Tone: Sendable {
        /// Accent text on light glass.
        case accent
        /// Error-coloured text on light glass.
        case destructive
        /// White text on dark glass, for camera screens.
        case onDark
    }

    var tone = Tone.accent
    var size = AppButtonSize.regular

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(ButtonLabelStyle())
            .appText(size.text, color)
            .lineLimit(1)
            .padding(.horizontal, AppLayout.margin)
            .frame(maxWidth: .infinity, minHeight: size.height)
            .contentShape(.capsule)
            .appGlass(tone == .onDark ? .dark : .regular, in: .capsule, interactive: true)
    }

    private var color: Color {
        switch tone {
        case .accent: .accentText
        case .destructive: .error
        case .onDark: .white
        }
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }

    static func secondary(_ tone: SecondaryButtonStyle.Tone, size: AppButtonSize = .regular) -> SecondaryButtonStyle {
        SecondaryButtonStyle(tone: tone, size: size)
    }
}
