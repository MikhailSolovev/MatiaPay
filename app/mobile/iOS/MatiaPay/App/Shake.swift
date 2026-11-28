import SwiftUI
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("MatiaPay.deviceDidShake")
}

extension UIWindow {
    // Motion events travel up the responder chain and end at the window, so this sees a
    // shake whichever view is first responder.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: nil)
        }
        super.motionEnded(motion, with: event)
    }
}

extension View {
    func onShake(perform action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in action() }
    }
}

#if DEBUG
/// UI-test hook: XCUITest cannot shake the device. With the launch arguments
/// `-uiTestShakeButton YES` this button is on screen and posts what a real shake posts.
struct ShakeTestButton: View {
    var body: some View {
        if UserDefaults.standard.bool(forKey: "uiTestShakeButton") {
            Button { NotificationCenter.default.post(name: .deviceDidShake, object: nil) } label: {
                // Invisible and small, so screenshots stay clean and nothing under it is covered.
                Color.clear.frame(width: 12, height: 12).contentShape(Rectangle())
            }
            .accessibilityLabel("Shake")
            .accessibilityIdentifier("debug.shake")
        }
    }
}
#endif
