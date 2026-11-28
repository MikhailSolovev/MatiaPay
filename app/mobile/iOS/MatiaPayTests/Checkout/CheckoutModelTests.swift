import CaptureCore
import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

@MainActor
@Suite struct CheckoutModelTests {
    private let demo: Demo
    private let model: CheckoutModel

    init() {
        demo = Demo()
        demo.backend.delay = .zero
        demo.capture.script.stepDelay = .zero
        model = CheckoutModel(merchant: demo.backend, capture: demo.capture.service)
        model.pollInterval = .milliseconds(10)
        model.wrongGesturePause = .zero
        for key in [CheckoutAmount.Key.digit(1), .digit(2), .point, .digit(5)] { model.press(key) }
    }

    /// The newest payment as the backend has it now.
    private var newest: MerchantPayment { demo.backend.payments[0].merchantView }

    /// Waits for something that another task brings about; gives up after 5 s so a broken till fails the test instead of hanging it.
    private func wait(for condition: () -> Bool) async {
        for _ in 0..<1000 where !condition() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: Paid

    @Test func faceOnlyPaymentIsPaid() async {
        model.charge()
        await model.task?.value

        #expect(model.state == .paid(newest))
        #expect(newest.status == .paid)
        #expect(newest.amount == Money(minor: 1250))
        #expect(demo.backend.calls == [.startPayment, .submitEvidence])
    }

    @Test func doneClearsTheAmountAndRefreshesToday() async {
        demo.backend.payments = []
        model.charge()
        await model.task?.value

        model.done()
        await wait { model.todayMinor != nil }

        #expect(model.state == .enteringAmount)
        #expect(model.amount == CheckoutAmount())
        #expect(model.todayMinor == 1250)
    }

    // MARK: m01

    @Test func zeroAmountDoesNotCharge() {
        model.press(.clear)

        model.charge()

        #expect(model.state == .enteringAmount)
        #expect(model.task == nil)
    }

    @Test func startPaymentFailureStaysOnTheKeypad() async {
        demo.backend.failures[.startPayment] = .unavailable("connection refused")

        model.charge()
        #expect(model.state == .starting)
        await model.task?.value

        #expect(model.state == .enteringAmount)
        #expect(model.startError == .unavailable("connection refused"))
        #expect(model.amount.minor == 1250)

        model.press(.backspace)
        #expect(model.startError == nil)
    }

    @Test func unknownGestureCountsAsNotStarted() async {
        demo.backend.gesture = .unspecified

        model.charge()
        await model.task?.value

        #expect(model.state == .enteringAmount)
        #expect(model.startError == .server(code: "client", message: "unknown gesture"))
    }

    @Test func cameraDeniedStartsNoPayment() async {
        demo.capture.script.cameraAccess = false

        model.charge()
        await model.task?.value

        #expect(model.state == .enteringAmount)
        #expect(model.cameraDenied)
        #expect(demo.backend.calls == [])
    }

    @Test func todayAddsUpTodaysPaidPayments() async {
        let yesterday = Calendar.current.startOfDay(for: .now).addingTimeInterval(-60)
        demo.backend.pageSize = 2
        demo.backend.payments = [
            DemoPayment(id: "1", amountMinor: 1250, status: .paid, createdAt: .now),
            DemoPayment(id: "2", amountMinor: 900, status: .declined, createdAt: .now),
            DemoPayment(id: "3", amountMinor: 480, status: .paid, createdAt: .now),
            DemoPayment(id: "4", amountMinor: 300, status: .refunded, createdAt: .now),
            DemoPayment(id: "5", amountMinor: 7000, status: .paid, createdAt: yesterday),
            DemoPayment(id: "6", amountMinor: 100, status: .paid, createdAt: yesterday),
            DemoPayment(id: "7", amountMinor: 100, status: .paid, createdAt: yesterday),
        ]

        await model.loadToday()

        #expect(model.todayMinor == 1730)
        // The page with the first payment from before midnight is the last one read.
        #expect(demo.backend.calls == [.merchantPayments, .merchantPayments, .merchantPayments])
    }

    @Test func todayKeepsTheLastNumberWhenTheLoadFails() async {
        demo.backend.payments = [DemoPayment(id: "1", amountMinor: 1250, status: .paid, createdAt: .now)]
        await model.loadToday()
        demo.backend.failures[.merchantPayments] = .unavailable("connection refused")

        await model.loadToday()

        #expect(model.todayMinor == 1250)
    }

    // MARK: m02, m03

    @Test func popupClosesWhenTheCameraSeesAFace() async {
        demo.capture.script.stepDelay = .milliseconds(100)

        model.charge()
        await wait { model.state != .starting }
        #expect(model.state == .turnToCustomer)
        #expect(model.gate == .waitingForFace(.noFace))
        #expect(model.gesture == .victory)

        await wait { model.state != .turnToCustomer }
        #expect(model.state == .showGesture)
        #expect(model.gate == .waitingForGesture)

        await model.task?.value
        #expect(model.state == .paid(newest))
    }

    @Test func cancelOnThePopupKeepsTheAmount() async {
        demo.capture.script.stepDelay = .seconds(60)
        model.charge()
        await wait { model.state == .turnToCustomer }
        let sale = model.task

        model.cancel()
        await sale?.value

        #expect(model.state == .enteringAmount)
        #expect(model.amount.minor == 1250)
        #expect(demo.backend.calls == [.startPayment])
    }

    @Test func wrongGestureIsAskedAgainTwiceThenNotRecognised() async {
        demo.capture.script.payment = .wrongGesture

        model.charge()
        await model.task?.value

        #expect(model.state == .declined(.notRecognised, onPayersPhone: false))
        #expect(model.wrongGestures == 2)
        // Nothing was sent.
        #expect(demo.backend.calls == [.startPayment])
    }

    @Test func rightGestureAfterAWrongOnePays() async {
        demo.capture.script.payment = .wrongGesture
        demo.capture.script.stepDelay = .milliseconds(100)

        model.charge()
        await wait { model.wrongGestures == 1 }
        demo.capture.script.payment = .captured
        await model.task?.value

        #expect(model.state == .paid(newest))
        #expect(demo.backend.calls == [.startPayment, .submitEvidence])
    }

    @Test func timeRunsOutBeforeTheGesture() async {
        demo.capture.script.payment = .never
        demo.backend.challengeSeconds = 0.2

        model.charge()
        await model.task?.value

        #expect(model.state == .declined(.expired, onPayersPhone: false))
        #expect(abs(model.window - 0.2) < 0.05)
        #expect(demo.backend.calls == [.startPayment])
    }

    // MARK: m04 to m07

    @Test(arguments: [DeclineReason.notRecognised, .expired, .rejectedByPayer, .cardDeclined, .unspecified])
    func declinedWithEveryReason(_ reason: DeclineReason) async {
        demo.backend.evidenceOutcome = .declined(reason)

        model.charge()
        await model.task?.value

        #expect(model.state == .declined(reason, onPayersPhone: false))
    }

    @Test func tryAgainIsANewPaymentForTheSameAmount() async {
        demo.backend.evidenceOutcome = .declined(.notRecognised)
        model.charge()
        await model.task?.value
        let first = newest
        demo.backend.evidenceOutcome = .paid

        model.tryAgain()
        #expect(model.isRetrying)
        await model.task?.value

        #expect(model.state == .paid(newest))
        #expect(newest.id != first.id)
        #expect(newest.amount == first.amount)
        #expect(model.isRetrying == false)
        #expect(demo.backend.calls == [.startPayment, .submitEvidence, .startPayment, .submitEvidence])
    }

    @Test func tryAgainThatCannotStartStaysDeclined() async {
        demo.backend.evidenceOutcome = .declined(.notRecognised)
        model.charge()
        await model.task?.value
        demo.backend.failures[.startPayment] = .timedOut

        model.tryAgain()
        await model.task?.value

        #expect(model.state == .declined(.notRecognised, onPayersPhone: false))
        #expect(model.startError == .timedOut)
        #expect(model.isRetrying == false)
    }

    @Test func payAnotherWayClearsTheAmount() async {
        demo.backend.evidenceOutcome = .declined(.cardDeclined)
        model.charge()
        await model.task?.value

        model.payAnotherWay()

        #expect(model.state == .enteringAmount)
        #expect(model.amount == CheckoutAmount())
    }

    @Test func stepUpThenThePayerApproves() async throws {
        demo.backend.evidenceOutcome = .stepUp
        model.charge()
        await wait { model.state == .confirmOnPhone }
        #expect(model.state == .confirmOnPhone)

        _ = try await demo.backend.confirmPayment(id: newest.id, approve: true)
        await model.task?.value

        #expect(model.state == .paid(newest))
        #expect(newest.status == .paid)
    }

    @Test func stepUpThenThePayerRejects() async throws {
        demo.backend.evidenceOutcome = .stepUp
        model.charge()
        await wait { model.state == .confirmOnPhone }

        _ = try await demo.backend.confirmPayment(id: newest.id, approve: false)
        await model.task?.value

        #expect(model.state == .declined(.rejectedByPayer, onPayersPhone: true))
    }

    @Test func threeDSecureWaitsThenPays() async {
        demo.backend.evidenceOutcome = .threeDS
        model.charge()
        await wait { model.state == .confirmOnPhone }
        #expect(model.state == .confirmOnPhone)

        demo.backend.finishThreeDS(orderID: demo.backend.payments[0].jccOrderID, passed: true)
        await model.task?.value

        #expect(model.state == .paid(newest))
    }

    @Test func threeDSecureNotPassedIsACardDecline() async {
        demo.backend.evidenceOutcome = .threeDS
        model.charge()
        await wait { model.state == .confirmOnPhone }

        demo.backend.finishThreeDS(orderID: demo.backend.payments[0].jccOrderID, passed: false)
        await model.task?.value

        #expect(model.state == .declined(.cardDeclined, onPayersPhone: true))
    }

    @Test func connectionLostWhileWaitingIsShownAndRecovers() async throws {
        demo.backend.evidenceOutcome = .stepUp
        model.charge()
        await wait { model.state == .confirmOnPhone }

        demo.backend.failures[.merchantPayment] = .unavailable("connection refused")
        await wait { model.connectionLost }
        #expect(model.connectionLost)
        #expect(model.state == .confirmOnPhone)

        demo.backend.failures[.merchantPayment] = nil
        await wait { !model.connectionLost }
        #expect(model.connectionLost == false)

        // Ends the polling.
        _ = try await demo.backend.confirmPayment(id: newest.id, approve: true)
        await model.task?.value
    }

    @Test func approvalAfterTheMerchantStoppedWaitingIsReported() async throws {
        demo.backend.evidenceOutcome = .stepUp
        model.charge()
        await wait { model.state == .confirmOnPhone }

        model.stopWaiting()
        #expect(model.state == .enteringAmount)
        #expect(model.amount.minor == 1250)

        _ = try await demo.backend.confirmPayment(id: newest.id, approve: true)
        await wait { model.lateApproval != nil }

        #expect(model.lateApproval == newest)
        #expect(model.state == .enteringAmount)
    }

    @Test func rejectionAfterTheMerchantStoppedWaitingIsSilent() async throws {
        demo.backend.evidenceOutcome = .stepUp
        model.charge()
        await wait { model.state == .confirmOnPhone }
        let sale = model.task
        model.stopWaiting()

        _ = try await demo.backend.confirmPayment(id: newest.id, approve: false)
        await sale?.value

        #expect(model.lateApproval == nil)
        #expect(model.state == .enteringAmount)
    }

    // MARK: Submit failures

    @Test func lostAnswerIsUnknownUntilCheckedAgain() async {
        demo.backend.failures[.submitEvidence] = .unavailable("connection refused")
        model.charge()
        await model.task?.value
        #expect(model.state == .failed(.unavailable("connection refused")))

        demo.backend.failures[.submitEvidence] = nil
        model.checkAgain()
        await model.task?.value

        #expect(model.state == .paid(newest))
    }

    @Test func closingAnUnknownResultKeepsTheAmount() async {
        demo.backend.failures[.submitEvidence] = .timedOut
        model.charge()
        await model.task?.value

        model.close()

        #expect(model.state == .enteringAmount)
        #expect(model.amount.minor == 1250)
    }

    @Test func unreadableEvidenceIsNotRecognised() async {
        demo.backend.failures[.submitEvidence] = .invalidRequest("evidence is not valid")

        model.charge()
        await model.task?.value

        #expect(model.state == .declined(.notRecognised, onPayersPhone: false))
    }
}
