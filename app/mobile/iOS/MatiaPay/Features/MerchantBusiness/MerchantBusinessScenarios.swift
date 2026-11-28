#if DEBUG
import Foundation

/// The demo states of this feature for UI tests and previews, picked with "-uiTestScenario <name>".
@MainActor
enum MerchantBusinessScenarios {
    static func apply(_ scenario: String, to demo: Demo) {
        switch scenario {
        case "business.today":
            // One payment per status, all taken today: the total is the two paid ones, €54.50.
            let now = Date.now
            demo.backend.payments = [
                DemoPayment(id: "MP-7Q4K-3006", amountMinor: 700, status: .awaitingEvidence, createdAt: now),
                DemoPayment(id: "MP-7Q4K-3005", amountMinor: 990, status: .awaitingConfirmation, createdAt: now, confirmationReason: .faceStepUp),
                DemoPayment(id: "MP-7Q4K-3004", amountMinor: 1250, status: .paid, customerName: "Anna K.", createdAt: now),
                // As the real backend answers today: without the customer's name.
                DemoPayment(id: "MP-7Q4K-3003", amountMinor: 4200, status: .paid, createdAt: now),
                DemoPayment(id: "MP-7Q4K-3002", amountMinor: 600, status: .declined, declineReason: .notRecognised, createdAt: now),
                DemoPayment(id: "MP-7Q4K-3001", amountMinor: 1840, status: .refunded, customerName: "Nikos A.", createdAt: now),
            ]
        case "business.empty":
            demo.backend.payments = []
        case "business.pages":
            // The sample payments come two at a time.
            demo.backend.pageSize = 2
        case "business.loadFails":
            demo.backend.failures[.merchantPayments] = .unavailable("connection refused")
        case "business.refundFails":
            // What the backend answers when the bank refuses a refund.
            demo.backend.failures[.refund] = .server(code: "internal", message: "internal error")
        default: break
        }
    }
}
#endif
