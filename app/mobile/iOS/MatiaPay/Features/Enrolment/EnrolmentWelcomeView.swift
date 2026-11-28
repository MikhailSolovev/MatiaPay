import SwiftUI

/// c01 Welcome: what MatiaPay is, and "Get started".
struct EnrolmentWelcomeView: View {
    let model: EnrolmentModel

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                Text("Pay with your face")
                    .appText(.largeTitle, .ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("c01.title")
                Text("No card, no phone, no PIN at the till.")
                    .appText(.body, .inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .accessibilityIdentifier("c01.subtitle")
                ListCard(hasTiles: true) {
                    IconTileRow(IconTile(.creditCard), title: "Nothing to take out at the till", titleStyle: .bodyEmphasis)
                        .accessibilityIdentifier("c01.point.till")
                    IconTileRow(IconTile(.handRaised), title: "A gesture you make in the moment confirms it's you", titleStyle: .bodyEmphasis)
                        .accessibilityIdentifier("c01.point.gesture")
                    IconTileRow(IconTile(.lock), title: "Face data encrypted, delete it anytime", titleStyle: .bodyEmphasis)
                        .accessibilityIdentifier("c01.point.faceData")
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.bottom, AppLayout.margin)
        }
        .screenBackground()
        .bottomBar {
            // "I already have an account" of the mock is left out: there is no sign-in to go to yet.
            Button("Get started") { Task { await model.getStarted() } }
                .buttonStyle(.primary(isLoading: model.isBusy))
                .accessibilityIdentifier("c01.getStarted")
        }
    }

    /// The brand glyph in a 176 pt bubble with the V sign in a 72 pt one over its lower right. Decorative.
    private var hero: some View {
        Image.faceScanHero
            .iconBox(96)
            .foregroundStyle(Color.accent)
            .frame(width: 176, height: 176)
            .background { EnrolmentBubble() }
            .overlay(alignment: .bottomTrailing) {
                Image.gestureVictory
                    .iconBox(40)
                    .foregroundStyle(Color.black)
                    .frame(width: 72, height: 72)
                    .background { EnrolmentBubble(fillOpacity: 0.72) }
                    .offset(x: 39.5, y: 20)
            }
            .padding(.top, 39)
            .padding(.bottom, 60)
            .accessibilityHidden(true)
    }
}
