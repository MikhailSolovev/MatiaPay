import SwiftUI

/// c07 Face pay ready: the end of enrolment. Shows the card that is charged and how to pay at the till.
struct FacePayReadyView: View {
    let model: EnrolmentModel
    @AccessibilityFocusState private var titleIsFocused: Bool
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                CheckmarkCircle(diameter: 104)
                    .padding(.top, 51)
                Text("Face pay is ready")
                    .appText(.largeTitle, .ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, 22)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleIsFocused)
                    .accessibilityIdentifier("c07.title")
                // The mock's "Daily face-pay limit €150" row is left out: the backend has no such limit.
                if let card = EnrolmentModel.cardLabel(maskedNumber: model.account.card.maskedNumber) {
                    ListCard {
                        ListRow {
                            // Side by side, or the value under the label when the text is large.
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 14) {
                                    Text("Card").appText(.body, .ink)
                                    Spacer(minLength: 0)
                                    Text(card.shown).appText(.body, .inkSecondary)
                                }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("Card").appText(.body, .ink)
                                    Text(card.shown).appText(.body, .inkSecondary)
                                }
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        // Otherwise VoiceOver reads four bullets.
                        .accessibilityLabel("Card, \(card.spoken)")
                        .accessibilityIdentifier("c07.card")
                    }
                    .padding(.top, 24)
                }
                SectionHeader("How to pay")
                    .padding(.top, AppLayout.sectionGap)
                ListCard(hasTiles: true) {
                    step(1, "Tell the cashier you pay by face")
                    step(2, "Look at their iPhone")
                    step(3, "Show the gesture on the screen")
                }
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.bottom, AppLayout.margin)
        }
        .screenBackground()
        .bottomBar {
            Button("Done") { model.done() }
                .buttonStyle(.primary)
                .accessibilityIdentifier("c07.done")
        }
        .onAppear {
            // The success is the first thing heard and felt.
            titleIsFocused = true
            appeared = true
        }
        .sensoryFeedback(.success, trigger: appeared)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        IconTileRow(IconTile(number: number), title: text, titleStyle: .body)
            .accessibilityLabel("Step \(number), \(text)")
            .accessibilityIdentifier("c07.step\(number)")
    }
}
