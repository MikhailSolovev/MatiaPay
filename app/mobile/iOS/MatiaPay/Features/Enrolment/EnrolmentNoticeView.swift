import SwiftUI
import UIKit

/// The full-screen notices the design does not draw: a rejected or in-review step, and no camera
/// access. One picture, one sentence, one or two buttons (the composition of m07 "Not recognised").
struct EnrolmentNoticeView: View {
    let model: EnrolmentModel
    let step: EnrolmentModel.Step
    @Environment(\.openURL) private var openURL
    @AccessibilityFocusState private var titleIsFocused: Bool
    @State private var confirmsDelete = false

    private struct Content {
        /// The prefix of the accessibility identifiers.
        var name: String
        var icon: Image
        var title: String
        var text: String
        var primary: String
        var secondary: String?
    }

    private var content: Content {
        switch step {
        case .idInReview:
            Content(
                name: "c03.inReview", icon: Image(systemName: "clock"), title: "We're checking your details",
                text: "We need to take a closer look. You don't need to do anything now.",
                primary: "Check again", secondary: "Scan another document"
            )
        case .selfieRejected:
            Content(
                name: "c05.rejected", icon: .question, title: "We couldn't confirm it's you",
                text: "Make sure your face is well lit and nobody else is in the picture.",
                primary: "Try again", secondary: "Scan ID again"
            )
        case .faceInReview:
            Content(
                name: "c05.inReview", icon: Image(systemName: "clock"), title: "We're checking your details",
                text: "We need to take a closer look before face pay can be turned on. You don't need to do anything now.",
                primary: "Check again", secondary: "Delete my face data"
            )
        case .cameraDenied:
            Content(
                name: "cameraDenied", icon: Image(systemName: "camera"), title: "Allow camera access",
                text: "MatiaPay needs the camera to scan your ID and take your selfie.",
                primary: "Open Settings", secondary: "Not now"
            )
        default:
            Content(
                name: "c03.rejected", icon: .question, title: "We couldn't accept this document",
                text: "Check that it has not expired and that the photo and the bottom lines are sharp, without glare.",
                primary: "Try again", secondary: nil
            )
        }
    }

    var body: some View {
        let content = content
        ScrollView {
            VStack(spacing: 0) {
                content.icon
                    .iconBox(84)
                    .foregroundStyle(Color(hex: 0x59636D))
                    .frame(width: 150, height: 150)
                    .background { EnrolmentBubble() }
                    .padding(.top, 131)
                    .accessibilityHidden(true)
                Text(content.title)
                    .appText(.title1, .ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, 40)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleIsFocused)
                    .accessibilityIdentifier("\(content.name).title")
                Text(content.text)
                    .appText(.body, .inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                    .accessibilityIdentifier("\(content.name).text")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, AppLayout.margin)
            .padding(.bottom, AppLayout.margin)
        }
        .screenBackground()
        .bottomBar {
            Button(content.primary) { primaryAction() }
                .buttonStyle(.primary(isLoading: model.isBusy))
                .accessibilityIdentifier("\(content.name).primary")
            if let secondary = content.secondary {
                Button(secondary) { secondaryAction() }
                    .buttonStyle(.secondary)
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("\(content.name).secondary")
            }
        }
        .onAppear { titleIsFocused = true }
        .confirmationDialog("Delete your face data?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete my face data", role: .destructive) { Task { await model.deleteFaceData() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your ID check and your selfie are removed. You can scan your ID again afterwards.")
        }
    }

    private func primaryAction() {
        switch step {
        case .idInReview, .faceInReview: Task { await model.checkAgain() }
        case .selfieRejected: model.takeSelfieAgain()
        // iOS asks for the camera once; after a no only Settings can turn it on.
        case .cameraDenied: if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        default: model.scanIDAgain()
        }
    }

    private func secondaryAction() {
        switch step {
        case .faceInReview: confirmsDelete = true
        case .cameraDenied: model.close()
        default: model.scanIDAgain()
        }
    }
}
