import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

@MainActor
@Suite struct TransactionDetailsModelTests {
    /// What the model passed on for the list row.
    @MainActor
    private final class Changes {
        var all: [MerchantPayment] = []
    }

    private let demo: Demo
    private let changes = Changes()
    private var backend: DemoBackend { demo.backend }
    /// The newest sample payment (€12.50, paid at the start) as the backend holds it now.
    private var newest: MerchantPayment { backend.payments[0].merchantView }

    init() {
        demo = Demo()
        demo.backend.delay = .zero
    }

    private func makeModel(_ payment: MerchantPayment) -> TransactionDetailsModel {
        TransactionDetailsModel(payment: payment, api: backend, pollInterval: .zero) { [changes] in changes.all.append($0) }
    }

    // MARK: Refund

    @Test func refundTurnsAPaidPaymentRefunded() async {
        let model = makeModel(newest)
        #expect(model.canRefund)

        await model.refund()

        #expect(model.payment == newest)
        #expect(model.payment.status == .refunded)
        #expect(changes.all == [newest])
        #expect(model.refundFailure == nil)
        #expect(!model.canRefund)
        #expect(!model.isRefunding)
    }

    @Test func aDeclinedPaymentIsNeverSentForARefund() async {
        let model = makeModel(backend.payments[2].merchantView)
        #expect(!model.canRefund)
        #expect(!model.showsVerification)

        await model.refund()

        #expect(backend.calls == [])
    }

    @Test func aRefundThatIsNotAllowedShowsWhatThePaymentIsNow() async {
        let model = makeModel(newest)
        // The status changed under the screen.
        backend.payments[0].status = .declined
        backend.payments[0].declineReason = .cardDeclined

        await model.refund()

        #expect(backend.calls == [.refund, .merchantPayment])
        #expect(model.payment == newest)
        #expect(model.payment.status == .declined)
        #expect(model.refundFailure == nil)
    }

    @Test func aFailedRefundSaysSoAndCanBeTriedAgain() async {
        backend.failures[.refund] = .server(code: "internal", message: "internal error")
        let model = makeModel(newest)

        await model.refund()
        #expect(model.refundFailure == "Nothing was refunded. Try again.")
        #expect(model.payment.status == .paid)
        #expect(!model.isRefunding)
        #expect(changes.all == [])

        backend.failures = [:]
        model.refundFailure = nil
        await model.refund()
        #expect(model.payment.status == .refunded)
        #expect(model.refundFailure == nil)
    }

    @Test func aFailedRefundThatDidGoThroughShowsRefunded() async {
        backend.failures[.refund] = .server(code: "internal", message: "internal error")
        let model = makeModel(newest)
        // The bank refunded, the answer was lost.
        backend.payments[0].status = .refunded

        await model.refund()

        #expect(model.payment == newest)
        #expect(model.payment.status == .refunded)
        #expect(model.refundFailure == nil)
    }

    @Test func aFailedRefundNobodyCanCheckDoesNotClaimNothingWasRefunded() async {
        backend.failures[.refund] = .timedOut
        backend.failures[.merchantPayment] = .unavailable("connection refused")
        let model = makeModel(newest)

        await model.refund()

        #expect(model.refundFailure == "Check your connection and try again.")
        #expect(model.payment.status == .paid)
    }

    // MARK: Refresh

    @Test func refreshTakesWhatTheBackendHolds() async {
        // The list gave a payment that still waited; meanwhile the payer confirmed it.
        var stale = newest
        stale.status = .awaitingConfirmation
        let model = makeModel(stale)
        #expect(!model.showsVerification)

        await model.refresh()

        #expect(model.payment == newest)
        #expect(changes.all == [newest])
        #expect(model.showsVerification)
    }

    @Test func aFailedRefreshKeepsWhatTheListGave() async {
        backend.failures[.merchantPayment] = .unavailable("connection refused")
        let model = makeModel(newest)

        await model.refresh()

        #expect(model.payment == newest)
        #expect(changes.all == [])
    }
}
