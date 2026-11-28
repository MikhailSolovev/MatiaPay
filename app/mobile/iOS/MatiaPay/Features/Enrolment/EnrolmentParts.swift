import SwiftUI

/// The dim layer of the camera screens: everything but the opening (the ID frame, the face oval).
struct EnrolmentCameraDimmer: View {
    /// The opening in global coordinates; empty until it is laid out.
    let opening: CGRect
    /// nil cuts an ellipse.
    var cornerRadius: CGFloat?

    var body: some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            let hole = opening.offsetBy(dx: -origin.x, dy: -origin.y)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: geometry.size))
                if let cornerRadius {
                    path.addRoundedRect(in: hole, cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: .continuous)
                } else {
                    path.addEllipse(in: hole)
                }
            }
            .fill(Color.cameraDimmer, style: FillStyle(eoFill: true))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The light bubble behind an illustration (c01 hero, the notice screens). Drawn, not system glass:
/// it is content, and glass is for controls.
struct EnrolmentBubble: View {
    var fillOpacity = 0.5

    var body: some View {
        Circle()
            .fill(Color.white.opacity(fillOpacity))
            .shadow(color: Color(hex: 0x10222C, opacity: 0.1), radius: 14, x: 0, y: 8)
            .overlay { Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1) }
    }
}

/// The top bar of c02 and c06: one back button. Every back in enrolment leads to c01.
struct EnrolmentBackBar: View {
    let identifier: String
    let action: () -> Void

    var body: some View {
        HStack {
            Button("Back", systemImage: "chevron.left", action: action)
                .buttonStyle(.glassCircle)
                .accessibilityIdentifier(identifier)
            Spacer()
        }
        .padding(.horizontal, AppLayout.navInset)
    }
}

/// Speaks a change that is only visible (the pill of a camera screen) to VoiceOver.
@MainActor
func enrolmentAnnounce(_ text: String) {
    AccessibilityNotification.Announcement(text).post()
}
