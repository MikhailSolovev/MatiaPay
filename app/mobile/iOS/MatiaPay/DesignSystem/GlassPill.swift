import SwiftUI

/// Glass capsule of the top bar and the camera screens: 40 pt high (46 for the c05 instruction), content in a row.
/// Content is ink on light glass and white on dark glass unless it sets its own colour.
struct GlassPill<Content: View>: View {
    var glass = AppGlass.regular
    var height: CGFloat = 40
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .foregroundStyle(glass == .dark ? Color.white : Color.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: height)
            .appGlass(glass, in: .capsule)
    }
}

extension GlassPill where Content == GlassPillLabel {
    /// A title in `pillTitle` with an optional leading 20 pt icon.
    init(_ title: String, icon: Image? = nil, glass: AppGlass = .regular) {
        self.init(glass: glass) { GlassPillLabel(title: title, icon: icon) }
    }
}

struct GlassPillLabel: View {
    let title: String
    let icon: Image?

    var body: some View {
        icon?.iconBox(20)
        Text(title).appText(.pillTitle).lineLimit(1)
    }
}
