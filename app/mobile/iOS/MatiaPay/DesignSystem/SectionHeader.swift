import SwiftUI

/// Uppercase header above a card ("TODAY", "HOW TO PAY"): 16 pt in from the card edge, 8 pt above the card.
/// Leave `AppLayout.sectionGap` between it and the card before it.
struct SectionHeader: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .appText(.sectionHeader, .inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .padding(.leading, 16)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}
