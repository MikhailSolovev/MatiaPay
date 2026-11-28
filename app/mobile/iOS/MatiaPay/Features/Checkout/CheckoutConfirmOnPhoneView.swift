import MatiaPayAPI
import SwiftUI

/// m06 Confirm on your phone: the payer approves in their own app (our step-up or the bank's 3-D Secure;
/// the merchant's contract does not tell them apart). There is no push, so the text sends them to the app.
struct CheckoutConfirmOnPhoneView: View {
    let amount: Money
    let connectionLost: Bool
    let stopWaiting: () -> Void
    @State private var asksToStop = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                phone
                    .padding(.top, 56)
                    .accessibilityHidden(true)
                Text("Confirm on your phone")
                    .appText(.title1, .ink)
                    .padding(.top, 50)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("m06.title")
                Text("Open the MatiaPay app on your phone to approve \(amount.formatted())")
                    .appText(.bodyLarge, .inkSecondary)
                    .padding(.top, 10)
                    .accessibilityIdentifier("m06.text")
                HStack(spacing: 10) {
                    Spinner()
                    Text("Waiting for approval")
                        .appText(.subhead, .inkSecondary)
                        .accessibilityIdentifier("m06.waiting")
                }
                .padding(.top, 30)
                if connectionLost {
                    Text("Connection lost. Still trying…")
                        .appText(.subhead, .errorText)
                        .padding(.top, 8)
                        .accessibilityIdentifier("m06.connectionLost")
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, AppLayout.margin)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .bottomBar {
            // The whole width takes the tap.
            Button { asksToStop = true } label: { Text("Cancel").frame(maxWidth: .infinity) }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("m06.cancel")
        }
        .screenBackground()
        // The contract has no cancel: the payer can still approve after the merchant walks away.
        .popup(isPresented: $asksToStop) {
            VStack(spacing: 8) {
                Text("Stop waiting?")
                    .appText(.title2, .ink)
                    .accessibilityIdentifier("m06.stop.title")
                Text("Your customer can still approve this payment on their phone for the next 2 minutes.")
                    .appText(.subhead, .inkSecondary)
            }
            Button("Keep waiting") { asksToStop = false }
                .buttonStyle(.primary)
                .accessibilityIdentifier("m06.stop.keepWaiting")
            Button("Stop waiting", action: stopWaiting)
                .buttonStyle(.textLink)
                .accessibilityIdentifier("m06.stop.stopWaiting")
        }
    }

    /// The drawing: a phone with the app's request lying across it.
    private var phone: some View {
        RoundedRectangle(cornerRadius: 38, style: .continuous)
            .fill(Color.illustrationDark)
            .strokeBorder(.white, lineWidth: 6)
            .frame(width: 170, height: 300)
            .shadow(color: Color(hex: 0x10222C, opacity: 0.2), radius: 23, x: 0, y: 20)
            .overlay(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image.faceScan
                            .iconBox(16)
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.accent, in: .rect(cornerRadius: 7))
                        Text("MatiaPay").appText(.footnoteEmphasis, .ink)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Confirm \(amount.formatted())")
                            .font(AppFont.semiBold.size(15))
                            .foregroundStyle(Color.ink)
                        Text("Open the app to approve").appText(.footnote, .inkSecondary)
                    }
                }
                .lineLimit(1)
                .padding(EdgeInsets(top: 13, leading: 15, bottom: 13, trailing: 15))
                .frame(width: 277, alignment: .leading)
                .appGlass(.regular, in: .rect(cornerRadius: 24))
                .padding(.top, 56)
                .dynamicTypeSize(.large)
            }
    }
}
