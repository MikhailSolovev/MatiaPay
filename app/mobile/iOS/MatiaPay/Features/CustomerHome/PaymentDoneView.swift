import MatiaPayAPI
import SwiftUI

/// c09 "Payment done": the payment the customer just approved went through.
/// "View receipt" and "Report a problem" of the design lead nowhere yet and are left out.
struct PaymentDoneView: View {
    let payment: CustomerPayment
    /// The card linked now ("411111**1111"): a payment does not carry the card it was charged to.
    let cardNumber: String
    let done: () -> Void
    @State private var appeared = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    CheckmarkCircle()
                    Text("Paid \(payment.amount.formatted())")
                        .appText(.largeTitle, .ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 22)
                    // Empty until the backend fills the merchant's name.
                    if !payment.merchantName.isEmpty {
                        Text("at \(payment.merchantName)")
                            .appText(.body, .inkSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .padding(.top, 4)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("c09.title")

                ListCard {
                    if let created = payment.createdDate {
                        row("Time", CustomerHomeFormat.dayAndTime(created), id: "c09.time")
                    }
                    if let card = CustomerHomeFormat.cardLabel(maskedNumber: cardNumber) {
                        // VoiceOver would read the four bullets one by one.
                        row("Card", card, spoken: card.replacing("••••", with: "ending"), id: "c09.card")
                    }
                    // The contract tells the customer nothing about the checks: the same for every payment.
                    row("Verified by", "Face + gesture", spoken: "face and gesture", id: "c09.verifiedBy")
                }
                .padding(.top, 28)
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.top, 61)
        }
        .screenBackground()
        .bottomBar {
            Button("Done", action: done)
                .buttonStyle(.primary)
                .accessibilityIdentifier("c09.done")
        }
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear { appeared = true }
    }

    private func row(_ label: String, _ value: String, spoken: String? = nil, id: String) -> some View {
        ListRow {
            Text(label).appText(.body, .ink).fixedSize()
            Spacer(minLength: 0)
            Text(value).appText(.body, .inkSecondary).lineLimit(1).truncationMode(.middle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(spoken ?? value)")
        .accessibilityIdentifier(id)
    }
}
