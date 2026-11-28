import MatiaPayAPI
import SwiftUI

/// c08 "Confirm payment": the sheet over home for a payment that waits for the customer. Two kinds
/// (product decision 0011): our own question with "Confirm payment" / "This wasn't me", and the
/// bank's 3-D Secure check with one "Continue" that opens JCC's screen.
struct ConfirmPaymentSheet: View {
    let model: CustomerHomeModel
    /// What the sheet opened with: still shown while it slides away after the model let go of it.
    let shown: CustomerHomeModel.Confirmation
    @State private var contentHeight: CGFloat = 369

    private var confirmation: CustomerHomeModel.Confirmation { model.confirmation ?? shown }
    private var payment: CustomerPayment { confirmation.payment }
    private var isThreeDS: Bool { payment.confirmationReason == .threeDs }

    var body: some View {
        BottomSheetCard {
            // Scrolls only when the largest text sizes make the content taller than the screen.
            ScrollView {
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // The sheet is as tall as its content: 36 above it is BottomSheetCard's, 31 below is the design's.
        .presentationDetents([.height(36 + contentHeight + 31)])
        .presentationDragIndicator(.visible)
        // A swipe is no answer, but it must not hide an answer that is on its way.
        .interactiveDismissDisabled(confirmation.isBusy)
        .locksModeSwitch()
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconTile(.storefront, size: .large)
                VStack(alignment: .leading, spacing: 0) {
                    // The backend does not fill the merchant's name yet.
                    Text(payment.merchantName.isEmpty ? "Payment request" : payment.merchantName)
                        .appText(.headline, .ink)
                        .lineLimit(1)
                    if let created = payment.createdDate {
                        TimelineView(.periodic(from: .now, by: 20)) { timeline in
                            Text(CustomerHomeFormat.age(of: created, now: timeline.date)).appText(.subhead, .inkSecondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("c08.merchant")

            Text(payment.amount.formatted())
                .appText(.amountSheet, .ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(CustomerHomeFormat.spokenAmount(payment.amount))
                .accessibilityIdentifier("c08.amount")
                .padding(.top, 22)

            Text(isThreeDS ? "Your bank asks you to confirm" : "Is this you paying now?")
                .appText(.title3, .ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("c08.question")
                .padding(.top, 4)

            if let error = confirmation.error {
                Text(isThreeDS ? "\(error.title). \(error.advice)" : "Couldn't send your answer. Check your connection and try again.")
                    .appText(.footnote, .errorText)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("c08.error")
                    .padding(.top, 12)
            }

            VStack(spacing: AppLayout.buttonGap) {
                if isThreeDS { threeDSButton } else { answerButtons }
            }
            .disabled(confirmation.isBusy)
            .padding(.top, 24)

            Text(isThreeDS ? "You have about 2 minutes." : "Your bank may ask you to confirm in its app.")
                .appText(.footnote, .inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var answerButtons: some View {
        Button("Confirm payment") { Task { await model.answer(approve: true) } }
            .buttonStyle(.primary(isLoading: confirmation.step == .sending(approve: true)))
            .accessibilityIdentifier("c08.approve")
        Button {
            Task { await model.answer(approve: false) }
        } label: {
            if confirmation.step == .sending(approve: false) { Spinner() } else { Text("This wasn't me") }
        }
        .buttonStyle(.secondary(.destructive))
        .accessibilityLabel("This wasn't me")
        .accessibilityIdentifier("c08.reject")
    }

    private var threeDSButton: some View {
        Button("Continue") { Task { await model.passThreeDSecure() } }
            .buttonStyle(.primary(isLoading: confirmation.step == .threeDS))
            .accessibilityIdentifier("c08.threeDS")
    }
}
