import SwiftUI

/// The glass looks of the control layer. Content (cards, popups, menus) is never glass.
enum AppGlass: Sendable {
    /// Light screens: pills, keypad keys, secondary buttons, tab bar.
    case regular
    /// Decorative bubbles over a coloured background (m03 gesture bubble, m05 check bubble).
    case clear
    /// Camera screens. Content on it is white.
    case dark
}

extension View {
    /// iOS 26 Liquid Glass behind the view. `interactive` adds the system press response: buttons only.
    /// Wrap neighbouring glass views in one `GlassEffectContainer`: glass cannot sample other glass.
    @ViewBuilder
    func appGlass(_ kind: AppGlass = .regular, in shape: some Shape = .capsule, interactive: Bool = false) -> some View {
        switch kind {
        case .regular:
            glassEffect(.regular.interactive(interactive), in: shape)
        case .clear:
            glassEffect(.clear.interactive(interactive), in: shape)
        case .dark:
            glassEffect(.regular.tint(Color.ink.opacity(0.38)).interactive(interactive), in: shape)
        }
    }
}
