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
