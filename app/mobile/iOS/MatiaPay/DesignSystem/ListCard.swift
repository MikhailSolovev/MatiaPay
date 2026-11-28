import SwiftUI

/// A card of rows with a divider between them. `hasTiles` starts the dividers after the icon tile, as on c06.
struct ListCard<Content: View>: View {
    var hasTiles = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        CardDivider(inset: hasTiles ? 66 : 16)
                    }
                    row
                }
            }
        }
        .card()
    }
}

/// One row of a `ListCard`: columns 14 pt apart, padding 16 x 13, at least 56 pt high.
struct ListRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 14) { content }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}

/// 1 pt line between rows, running to the trailing edge.
struct CardDivider: View {
    var inset: CGFloat = 16

    var body: some View {
        Color.divider
            .frame(height: 1)
            .padding(.leading, inset)
    }
}
