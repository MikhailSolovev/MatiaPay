#if DEBUG
import Foundation
import MatiaPayAPI

/// The demo states of this feature for UI tests and previews, picked with "-uiTestScenario <name>".
/// All of them need "enrolled" first: home shows only for an account with face pay on.
@MainActor
enum CustomerHomeScenarios {
    /// The payment the two "waiting" scenarios put on top of the list.
    static let waitingPaymentID = "MP-7Q4K-2300"

    static func apply(_ scenario: String, to demo: Demo) {
        let backend = demo.backend
        let down = APIError.unavailable("connection refused")
        switch scenario {
        // c08 comes up by itself: our own question to the payer.
        case "customerHome.waitingStepUp":
            backend.payments.insert(DemoPayment(id: waitingPaymentID, amountMinor: 4200, status: .awaitingConfirmation, createdAt: .now, confirmationReason: .faceStepUp), at: 0)
        // c08 comes up by itself: the bank's 3-D Secure check.
        case "customerHome.waitingThreeDS":
            backend.payments.insert(DemoPayment(id: waitingPaymentID, amountMinor: 4200, status: .awaitingConfirmation, createdAt: .now, confirmationReason: .threeDs, jccOrderID: "demo-3ds-\(waitingPaymentID)"), at: 0)
        case "customerHome.threeDSFails":
            demo.jcc.threeDSPasses = false
        case "customerHome.threeDSCancelled":
            demo.jcc.threeDSOutcome = .cancelled
        case "customerHome.confirmFails":
            backend.failures[.confirmPayment] = down
        case "customerHome.empty":
            backend.payments = []
        // Two rows a page, so the list loads its second page at once.
        case "customerHome.paged":
            backend.pageSize = 2
        case "customerHome.loadFails":
            backend.failures[.customerPayments] = down
        case "customerHome.removeCardFails":
            backend.failures[.removeCard] = down
        case "customerHome.deleteFaceDataFails":
            backend.failures[.deleteFaceData] = down
        default: break
        }
    }
}
#endif
