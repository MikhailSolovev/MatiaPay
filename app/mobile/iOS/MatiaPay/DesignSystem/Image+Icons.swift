import SwiftUI

/// Every icon of the design. SF Symbols where one exists, vector assets (Resources/Assets.xcassets) otherwise.
/// Size any of them with `.iconBox(24)`; tint with `.foregroundStyle`.
extension Image {
    // Assets: template-rendered and resizable, so they fill the frame they are given.
    /// The brand glyph (face in a viewfinder). `faceid` must not be used: it may only refer to Apple's Face ID.
    static var faceScan: Image { Image("FaceScan").resizable() }
    /// Thinner version of the brand glyph for the 96 pt hero on c01.
    static var faceScanHero: Image { Image("FaceScanHero").resizable() }
    static var turnPhone: Image { Image("TurnPhone").resizable() }
    static var shakePhone: Image { Image("ShakePhone").resizable() }
    // Grey placeholder people for screens with no camera feed; original colours, use with `.scaledToFit()`.
    static var silhouetteSelfie: Image { Image("SilhouetteSelfie").resizable() }
    static var silhouetteCheckout: Image { Image("SilhouetteCheckout").resizable() }
    static var silhouetteIdPhoto: Image { Image("SilhouetteIdPhoto").resizable() }

    // Gestures of the payment challenge. Only the V sign is drawn in the design; the others are SF Symbols.
    static var gestureVictory: Image { Image("GestureVictory").resizable() }
    static var gestureThumbUp: Image { Image(systemName: "hand.thumbsup") }
    static var gestureOpenPalm: Image { Image(systemName: "hand.raised") }
    static var gesturePointingUp: Image { Image(systemName: "hand.point.up") }

    // SF Symbols.
    static var back: Image { Image(systemName: "chevron.left") }
    static var close: Image { Image(systemName: "xmark") }
    static var more: Image { Image(systemName: "ellipsis") }
    static var arrowLeft: Image { Image(systemName: "arrow.left") }
    static var checkmark: Image { Image(systemName: "checkmark") }
    static var backspace: Image { Image(systemName: "delete.left") }
    static var storefront: Image { Image("Storefront").resizable() }
    static var creditCard: Image { Image(systemName: "creditcard") }
    static var handRaised: Image { Image(systemName: "hand.raised") }
    static var lock: Image { Image(systemName: "lock") }
    static var idCard: Image { Image(systemName: "person.text.rectangle") }
    static var photo: Image { Image(systemName: "photo") }
    static var sun: Image { Image(systemName: "sun.max") }
    static var shieldCheck: Image { Image(systemName: "checkmark.shield") }
    static var list: Image { Image(systemName: "list.bullet") }
    static var question: Image { Image(systemName: "questionmark.circle") }
    static var trash: Image { Image(systemName: "trash") }
    static var refund: Image { Image(systemName: "arrow.uturn.backward") }
    static var signOut: Image { Image(systemName: "rectangle.portrait.and.arrow.right") }
    static var radioOff: Image { Image(systemName: "circle") }
    static var radioOn: Image { Image(systemName: "checkmark.circle") }
}

extension View {
    /// Puts an icon in a square box of the design: 24 in buttons and tabs, 20 in tiles, 28 in large tiles.
    /// An SF Symbol takes its size from the font, an asset image fills the frame.
    func iconBox(_ side: CGFloat) -> some View {
        font(.system(size: side * 5 / 6)).frame(width: side, height: side)
    }
}
