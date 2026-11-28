import SwiftUI

/// Layout constants shared by the screens (points; the design frame is 393 x 852).
enum AppLayout {
    /// Side margin of content, cards and buttons.
    static let margin: CGFloat = 20
    /// Side inset of the top bar (glass circles and pills).
    static let navInset: CGFloat = 16
    /// Side margin of centred text on camera screens.
    static let cameraMargin: CGFloat = 24
    /// Side inset of the floating tab bar.
    static let tabBarInset: CGFloat = 28
    /// Gap between the primary button and the tab bar below it (m01).
    static let tabBarGap: CGFloat = 14
    /// Space between a top bar and the first content under it.
    static let navGap: CGFloat = 10
    static let titleGap: CGFloat = 6
    static let cardGap: CGFloat = 12
    /// Space between a card and the section header under it.
    static let sectionGap: CGFloat = 22
    static let buttonGap: CGFloat = 12
    static let cardPadding: CGFloat = 16
    static let cardRadius: CGFloat = 15
}

extension View {
    /// Fills the screen and paints the background under the safe areas too.
    func screenBackground(_ color: Color = .appBackground) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(color)
    }

    /// Bottom button block: stacked with a 12 pt gap, 20 pt side margins, sitting on the bottom safe-area edge.
    func bottomBar(@ViewBuilder _ bar: () -> some View) -> some View {
        modifier(BottomBarModifier(bar: bar()))
    }
}

private struct BottomBarModifier<Bar: View>: ViewModifier {
    let bar: Bar
    @State private var bottomInset: CGFloat = 34

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: AppLayout.buttonGap) { bar }
                    .padding(.horizontal, AppLayout.margin)
                    .padding(.top, AppLayout.buttonGap)
                    // iPhones with a home button have no bottom inset; keep the buttons off the screen edge.
                    .padding(.bottom, bottomInset == 0 ? AppLayout.margin : 0)
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
    }
}
