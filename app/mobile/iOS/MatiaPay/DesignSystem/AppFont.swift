import SwiftUI

/// The Poppins faces bundled in Resources/Fonts and listed under UIAppFonts in Config/Info.plist.
/// The raw value is the PostScript name that `Font.custom` needs.
enum AppFont: String, CaseIterable {
    case regular = "Poppins-Regular"
    case medium = "Poppins-Medium"
    case semiBold = "Poppins-SemiBold"
    case bold = "Poppins-Bold"
    case extraBold = "Poppins-ExtraBold"

    func size(_ size: CGFloat) -> Font { .custom(rawValue, size: size) }
}
