import MatiaPayAPI
import SwiftUI
import UIKit

/// Entry point of the feature: the till of merchant mode. m01 is the tab's content; a payment in
/// progress (m02-m07) covers the whole screen, tab bar included.
struct CheckoutView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model: CheckoutModel?

    var body: some View {
        Group {
            if let model {
                CheckoutTillView(model: model)
            } else {
                Color.appBackground.ignoresSafeArea()
            }
        }
        .task {
            if model == nil {
                model = CheckoutModel(merchant: app.dependencies.merchant, capture: app.dependencies.capture)
            }
        }
    }
}

private struct CheckoutTillView: View {
    @Bindable var model: CheckoutModel
    @Environment(\.openURL) private var openURL
    @State private var isCovered = false

    var body: some View {
        CheckoutAmountEntryView(
            amount: model.amount,
            todayMinor: model.todayMinor,
            isStarting: model.state == .starting,
            startError: model.startError,
            press: { model.press($0) },
            charge: model.charge
        )
        .task { await model.loadToday() }
        .popup(isPresented: $model.cameraDenied) {
            IconCircle(icon: Image(systemName: "camera"))
            VStack(spacing: 8) {
                Text("Camera access is off")
                    .appText(.title2, .ink)
                    .accessibilityIdentifier("m01.cameraDenied.title")
                Text("MatiaPay needs the camera to recognise your customer. Turn it on in Settings.")
                    .appText(.subhead, .inkSecondary)
            }
            Button("Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .buttonStyle(.primary)
            .accessibilityIdentifier("m01.cameraDenied.settings")
            Button("Cancel") { model.cameraDenied = false }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("m01.cameraDenied.cancel")
        }
        .popup(isPresented: lateApprovalShown) {
            VStack(spacing: 8) {
                Text("Paid \(model.lateApproval?.amount.formatted() ?? "")")
                    .appText(.title2, .ink)
                    .accessibilityIdentifier("m01.lateApproval.title")
                Text("Your customer approved it after you stopped waiting. You can refund it in Transactions.")
                    .appText(.subhead, .inkSecondary)
            }
            Button("OK") { model.lateApproval = nil }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("m01.lateApproval.ok")
        }
        .fullScreenCover(isPresented: $isCovered) {
            CheckoutCoverView(model: model)
        }
        .onChange(of: model.state.isOnTheCover, initial: true) { _, covered in
            // No slide: m02 is a popup over m01, and the result screens return to the keypad at once.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { isCovered = covered }
        }
    }

    private var lateApprovalShown: Binding<Bool> {
        Binding { model.lateApproval != nil } set: { if !$0 { model.lateApproval = nil } }
    }
}
