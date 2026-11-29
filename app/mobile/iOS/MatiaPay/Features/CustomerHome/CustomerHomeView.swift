import MatiaPayAPI
import SwiftUI

/// Entry point of the feature (c08-c10): the customer's home once face pay is on. c10 is the
/// screen, c09 replaces it after a payment went through, c08 is a sheet over either.
struct CustomerHomeView: View {
    let session: CustomerSession
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: CustomerHomeModel?

    var body: some View {
        ZStack {
            if let model {
                if let payment = model.done {
                    PaymentDoneView(payment: payment, cardNumber: session.account.card.maskedNumber) { model.closeDone() }
                } else {
                    CustomerHistoryView(model: model)
                }
            }
        }
        .screenBackground()
        .bottomSheet(
            item: Binding(get: { model?.confirmation }, set: { if $0 == nil { model?.dismissConfirmation() } }),
            // Closing it is no answer, but it must not hide an answer that is on its way.
            canDismiss: model?.confirmation?.isBusy != true
        ) { confirmation in
            if let model { ConfirmPaymentSheet(model: model, shown: confirmation) }
        }
        // There are no pushes: the customer opens the app at the till, so the watch for a waiting
        // payment runs whenever home is on screen and the app is active, and only then.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let model = model ?? CustomerHomeModel(session: session, api: app.dependencies.customer, jcc: app.dependencies.jcc)
            self.model = model
            await model.watch()
        }
    }
}

#if DEBUG
#Preview("c10 History") {
    let app = AppEnvironment.demo("enrolled")
    CustomerHomeView(session: CustomerSession(api: app.dependencies.customer)).environment(app)
}

#Preview("c08 Confirm payment") {
    let app = AppEnvironment.demo("enrolled", "customerHome.waitingStepUp")
    CustomerHomeView(session: CustomerSession(api: app.dependencies.customer)).environment(app)
}
#endif
