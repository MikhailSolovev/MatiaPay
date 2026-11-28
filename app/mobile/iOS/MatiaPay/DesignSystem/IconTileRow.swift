import SwiftUI

/// List row with a leading tile, a title, an optional subtitle and an optional trailing view.
/// Defaults are the payment row of c10 (headline + footnote); pass `titleStyle: .bodyEmphasis` or `.body`
/// for one-line rows (c01, c07, m09) and `subtitleStyle: .subhead` for c06.
struct IconTileRow<Trailing: View>: View {
    private let tile: IconTile
    private let title: String
    private let titleStyle: AppText
    private let subtitle: String?
    private let subtitleStyle: AppText
    private let trailing: Trailing

    init(
        _ tile: IconTile,
        title: String,
        titleStyle: AppText = .headline,
        subtitle: String? = nil,
        subtitleStyle: AppText = .footnote,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.tile = tile
        self.title = title
        self.titleStyle = titleStyle
        self.subtitle = subtitle
        self.subtitleStyle = subtitleStyle
        self.trailing = trailing()
    }

    var body: some View {
        ListRow {
            tile
            VStack(alignment: .leading, spacing: 0) {
                Text(title).appText(titleStyle, .ink)
                if let subtitle {
                    Text(subtitle).appText(subtitleStyle, .inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .accessibilityElement(children: .combine)
    }
}

extension IconTileRow where Trailing == EmptyView {
    init(
        _ tile: IconTile,
        title: String,
        titleStyle: AppText = .headline,
        subtitle: String? = nil,
        subtitleStyle: AppText = .footnote
    ) {
        self.init(tile, title: title, titleStyle: titleStyle, subtitle: subtitle, subtitleStyle: subtitleStyle) {
            EmptyView()
        }
    }
}
