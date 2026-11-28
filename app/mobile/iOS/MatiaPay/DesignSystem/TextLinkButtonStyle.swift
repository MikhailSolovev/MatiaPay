import SwiftUI

/// Text-only button: "Cancel", "I already have an account", "Learn more". The tap area is at least 44 pt high.
/// Named `textLink` because SwiftUI's own `.link` button style exists and is unavailable on iOS.
struct TextLinkButtonStyle: ButtonStyle {
    enum Kind: Sendable {
        /// Medium 17 in accent text.
        case standard
        /// Medium 17 in the error colour.
        case destructive
        /// Medium 13 in accent text ("Learn more" under a paragraph).
        case footnote
    }

    var kind = Kind.standard

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .appText(kind == .footnote ? .footnoteLink : .link, kind == .destructive ? .error : .accentText)
            .padding(.horizontal, kind == .footnote ? 0 : 6)
            .frame(minHeight: kind == .footnote ? nil : 44)
            // The footnote link keeps its 18 pt line in the layout; only its tap area grows to 44.
            .contentShape(Rectangle().inset(by: kind == .footnote ? -13 : 0))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == TextLinkButtonStyle {
    static var textLink: TextLinkButtonStyle { TextLinkButtonStyle() }

    static func textLink(_ kind: TextLinkButtonStyle.Kind) -> TextLinkButtonStyle {
        TextLinkButtonStyle(kind: kind)
    }
}
