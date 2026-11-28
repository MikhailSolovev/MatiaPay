import MatiaPayAPI
import SwiftUI

/// m07: the payment was declined, or the time ran out before anything was sent. Customer-facing.
/// The mock draws "not recognised" only; the other reasons have the same layout.
struct CheckoutDeclinedView: View {
    let reason: DeclineReason
    /// It ended while the payer was asked on their own phone (m06).
    let onPayersPhone: Bool
    let isRetrying: Bool
    /// Why "Try again" could not start the next payment.
    let startError: APIError?
    let tryAgain: () -> Void
    let payAnotherWay: () -> Void

    var body: some View {
        CheckoutOutcomeLayout(
            id: "m07",
            icon: Image(systemName: copy.symbol),
            title: copy.title,
            text: copy.text,
            error: startError.map { "Couldn't start the payment. \($0.advice)" }
        ) {
            if copy.canRetry {
                Button("Try again", action: tryAgain)
                    .buttonStyle(.primary(.large, isLoading: isRetrying))
                    .accessibilityHint("Shows a new sign to make")
                    .accessibilityIdentifier("m07.tryAgain")
                Button("Pay another way", action: payAnotherWay)
                    .buttonStyle(.secondary(.accent, size: .large))
                    .disabled(isRetrying)
                    .accessibilityIdentifier("m07.payAnotherWay")
            } else {
                Button("Pay another way", action: payAnotherWay)
                    .buttonStyle(.primary(.large))
                    .accessibilityIdentifier("m07.payAnotherWay")
            }
        }
    }

    /// DECLINED always means the card was not charged, and when nothing was sent no charge can start:
    /// "No money was taken." is true in every row.
    private var copy: (symbol: String, title: String, text: String, canRetry: Bool) {
        switch reason {
        case .notRecognised:
            ("questionmark.circle", "We couldn't confirm it's you", "No money was taken.", true)
        case .expired:
            ("clock", onPayersPhone ? "Not confirmed in time" : "Time ran out", "No money was taken.", true)
        case .rejectedByPayer:
            // The account holder already said no: asking again would only repeat the question.
            ("xmark.circle", "Payment not approved", "It was rejected on the phone. No money was taken.", false)
        case .cardDeclined:
            // The same card would be charged again.
            ("creditcard", "The card payment didn't go through", "No money was taken.", false)
        case .unspecified, .UNRECOGNIZED:
            ("questionmark.circle", "The payment didn't go through", "No money was taken.", true)
        }
    }
}

/// The evidence was sent and no answer came. Shown to the merchant; it must not say "No money was taken".
struct CheckoutUnknownResultView: View {
    let checkAgain: () -> Void
    let close: () -> Void

    var body: some View {
        CheckoutOutcomeLayout(
            id: "unknown",
            icon: Image(systemName: "exclamationmark.triangle"),
            title: "We couldn't check the payment",
            text: "Don't charge again yet. It may have gone through.",
            error: nil
        ) {
            Button("Check again", action: checkAgain)
                .buttonStyle(.primary(.large))
                .accessibilityIdentifier("unknown.checkAgain")
            Button("Close", action: close)
                .buttonStyle(.secondary(.accent, size: .large))
                .accessibilityIdentifier("unknown.close")
        }
    }
}

/// The layout of m07: a glass circle with an icon, a title, a text, and the buttons at the bottom.
private struct CheckoutOutcomeLayout<Buttons: View>: View {
    let id: String
    let icon: Image
    let title: String
    let text: String
    let error: String?
    @ViewBuilder var buttons: Buttons

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                icon
                    .iconBox(84)
                    .foregroundStyle(Color(hex: 0x59636D))
                    .frame(width: 150, height: 150)
                    .appGlass(.regular, in: .circle)
                    .padding(.top, 120)
                    .accessibilityHidden(true)
                Text(title)
                    .appText(.title1, .ink)
                    .padding(.top, 40)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("\(id).title")
                Text(text)
                    .appText(.bodyLarge, .inkSecondary)
                    .padding(.top, 12)
                    .accessibilityIdentifier("\(id).text")
                if let error {
                    Text(error)
                        .appText(.subhead, .errorText)
                        .padding(.top, 16)
                        .accessibilityIdentifier("\(id).error")
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, AppLayout.margin)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomBar {
            GlassEffectContainer(spacing: AppLayout.buttonGap) {
                VStack(spacing: AppLayout.buttonGap) { buttons }
            }
        }
        .screenBackground()
    }
}
