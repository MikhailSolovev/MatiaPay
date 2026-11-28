#if DEBUG
import Foundation

/// The demo states of this feature for UI tests and previews, picked with "-uiTestScenario <name>".
@MainActor
enum CheckoutScenarios {
    static func apply(_ scenario: String, to demo: Demo) {
        switch scenario {
        // How the backend decides the evidence (default: paid).
        case "checkout.declined": demo.backend.evidenceOutcome = .declined(.notRecognised)
        case "checkout.cardDeclined": demo.backend.evidenceOutcome = .declined(.cardDeclined)
        case "checkout.stepUp": demo.backend.evidenceOutcome = .stepUp
        case "checkout.threeDS": demo.backend.evidenceOutcome = .threeDS
        // The payer's phone, 1.5 s after a payment starts to wait for it (with stepUp or threeDS).
        case "checkout.payerApproves": answerWaitingPayments(of: demo.backend, approve: true)
        case "checkout.payerRejects": answerWaitingPayments(of: demo.backend, approve: false)
        // Failures.
        case "checkout.startFails": demo.backend.failures[.startPayment] = .unavailable("connection refused")
        case "checkout.submitFails": demo.backend.failures[.submitEvidence] = .unavailable("connection refused")
        case "checkout.cameraDenied": demo.capture.script.cameraAccess = false
        case "checkout.wrongGesture": demo.capture.script.payment = .wrongGesture
        // Screens that pass too fast to look at otherwise.
        case "checkout.slowTurn":   // m02 stays 6 s
            demo.capture.script.stepDelay = .seconds(6)
        case "checkout.slowCapture":   // m03 stays until its 12 s countdown ends, then m07 "Time ran out"
            demo.capture.script.payment = .never
            demo.backend.challengeSeconds = 12
        case "checkout.slowBackend":   // m01 "starting" and m04 stay 5 s each
            demo.backend.delay = .seconds(5)
        case "checkout.paidStays":   // m05 waits for the tap
            CheckoutPaidView.autoCloseSeconds = 600
        default: break
        }
    }

    private static func answerWaitingPayments(of backend: DemoBackend, approve: Bool) {
        Task {
            while true {
                try? await Task.sleep(for: .milliseconds(200))
                guard let waiting = backend.payments.first(where: { $0.status == .awaitingConfirmation }) else { continue }
                try? await Task.sleep(for: .milliseconds(1500))
                if waiting.confirmationReason == .threeDs {
                    backend.finishThreeDS(orderID: waiting.jccOrderID, passed: approve)
                } else {
                    _ = try? await backend.confirmPayment(id: waiting.id, approve: approve)
                }
            }
        }
    }
}
#endif
