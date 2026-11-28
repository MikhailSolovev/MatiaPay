import Testing
import UIKit

@testable import MatiaPay

// Runs inside the app (the unit tests are hosted), so a font that is missing from the
// bundle or from UIAppFonts fails here instead of silently falling back to the system font.
@Suite struct AppFontTests {
    @Test(arguments: AppFont.allCases)
    func fontIsRegistered(font: AppFont) {
        #expect(UIFont(name: font.rawValue, size: 12) != nil)
    }
}
