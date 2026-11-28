import SwiftUI

/// A text style of the design: Poppins face, size, line height and tracking.
/// Apply with `.appText(.headline)` or `.appText(.subhead, .inkSecondary)`; it scales with Dynamic Type.
struct AppText: Sendable {
    let face: AppFont
    let size: CGFloat
    /// nil = the font's natural line height (1.5 x size); used by single-line labels.
    var lineHeight: CGFloat?
    var tracking: CGFloat = 0
    var uppercase = false
    var relativeTo: Font.TextStyle = .body

    var font: Font { .custom(face.rawValue, size: size, relativeTo: relativeTo) }
}

extension AppText {
    // Amounts.
    static let amountKeypad = AppText(face: .bold, size: 76, tracking: -1.5, relativeTo: .largeTitle)
    static let amountSheet = AppText(face: .bold, size: 60, tracking: -1, relativeTo: .largeTitle)
    static let amountDetail = AppText(face: .bold, size: 56, tracking: -1, relativeTo: .largeTitle)
    static let amountPaid = AppText(face: .extraBold, size: 48, tracking: -0.5, relativeTo: .largeTitle)
    static let amountCustomer = AppText(face: .bold, size: 44, lineHeight: 50, relativeTo: .largeTitle)
    static let amountTotal = AppText(face: .bold, size: 36, tracking: -0.5, relativeTo: .largeTitle)

    // Titles.
    static let largeTitle = AppText(face: .bold, size: 34, lineHeight: 41, tracking: 0.2, relativeTo: .largeTitle)
    static let title1 = AppText(face: .bold, size: 32, lineHeight: 38, relativeTo: .title)
    static let statusTitle = AppText(face: .bold, size: 30, relativeTo: .title)
    static let prompt = AppText(face: .bold, size: 24, relativeTo: .title2)
    static let promptSecondary = AppText(face: .medium, size: 24, relativeTo: .title2)
    static let title2 = AppText(face: .bold, size: 22, lineHeight: 28, relativeTo: .title2)
    static let title3 = AppText(face: .semiBold, size: 20, lineHeight: 25, relativeTo: .title3)

    // Body.
    static let bodyLargeEmphasis = AppText(face: .medium, size: 20, lineHeight: 25, relativeTo: .title3)
    static let bodyLarge = AppText(face: .regular, size: 20, lineHeight: 26, relativeTo: .title3)
    static let headline = AppText(face: .semiBold, size: 17, lineHeight: 22, relativeTo: .headline)
    static let bodyEmphasis = AppText(face: .medium, size: 17, lineHeight: 22)
    static let body = AppText(face: .regular, size: 17, lineHeight: 22)
    static let subhead = AppText(face: .regular, size: 15, lineHeight: 20, relativeTo: .subheadline)
    static let footnoteEmphasis = AppText(face: .semiBold, size: 13, lineHeight: 18, relativeTo: .footnote)
    static let footnoteLink = AppText(face: .medium, size: 13, lineHeight: 18, relativeTo: .footnote)
    static let footnote = AppText(face: .regular, size: 13, lineHeight: 18, relativeTo: .footnote)

    // Controls.
    static let buttonLarge = AppText(face: .semiBold, size: 19)
    static let button = AppText(face: .semiBold, size: 17)
    static let link = AppText(face: .medium, size: 17)
    static let keypadDigit = AppText(face: .regular, size: 32, relativeTo: .title)
    static let pillTitle = AppText(face: .semiBold, size: 15, relativeTo: .subheadline)
    static let pillValue = AppText(face: .medium, size: 15, relativeTo: .subheadline)
    static let sectionHeader = AppText(face: .semiBold, size: 13, tracking: 0.52, uppercase: true, relativeTo: .footnote)
    static let chip = AppText(face: .semiBold, size: 12, relativeTo: .caption)
    static let tabLabel = AppText(face: .semiBold, size: 12, lineHeight: 15, relativeTo: .caption)
}

extension View {
    /// Font, line height, tracking and case of `style`. `color` nil keeps the inherited foreground style.
    func appText(_ style: AppText, _ color: Color? = nil) -> some View {
        modifier(AppTextModifier(style: style, color: color))
    }
}

private struct AppTextModifier: ViewModifier {
    let style: AppText
    let color: Color?
    @ScaledMetric private var lineHeight: CGFloat

    init(style: AppText, color: Color?) {
        self.style = style
        self.color = color
        _lineHeight = ScaledMetric(wrappedValue: style.lineHeight ?? 0, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        let text = content
            .font(style.font)
            .tracking(style.tracking)
            .lineHeight(style.lineHeight == nil ? nil : .exact(points: lineHeight))
            .textCase(style.uppercase ? .uppercase : nil)
        if let color {
            text.foregroundStyle(color)
        } else {
            text
        }
    }
}
