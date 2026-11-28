import SwiftUI

/// Content card: white, 15 pt radius, soft shadow, 16 pt padding. Content is never glass.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(AppLayout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }
}

extension View {
    /// The card surface alone, with no padding.
    /// The shadows sit on the background shape: `.shadow` on the view would shadow every text inside it.
    func card() -> some View {
        background {
            RoundedRectangle(cornerRadius: AppLayout.cardRadius, style: .continuous)
                .fill(Color.surface)
                .shadow(color: .black.opacity(0.04), radius: 1.2, x: 0, y: 1)
                .shadow(color: Color(hex: 0x10222C, opacity: 0.05), radius: 10.5, x: 0, y: 6)
        }
    }
}
