import Foundation
import MatiaPayAPI
import Observation

/// m09: one payment of the merchant and its full refund.
@MainActor
@Observable
final class TransactionDetailsModel {
    private(set) var payment: MerchantPayment
    private(set) var isRefunding = false
    /// The message of the alert "Refund didn't go through"; nil while there is nothing to say.
    var refundFailure: String?

    private let api: any MerchantAPI
    private let pollInterval: Duration
    private let onChange: (MerchantPayment) -> Void

    /// - Parameter onChange: gets every newer state of the payment, so the list row follows.
    init(payment: MerchantPayment, api: any MerchantAPI, pollInterval: Duration = .seconds(3), onChange: @escaping (MerchantPayment) -> Void) {
        self.payment = payment
        self.api = api
        self.pollInterval = pollInterval
        self.onChange = onChange
    }

    /// Only a paid payment can be refunded, and only in full.
    var canRefund: Bool { payment.status == .paid }

    /// The contract carries no check results. A paid payment passed all three by definition; for any
    /// other status the screen must not hint at which check failed.
    var showsVerification: Bool { payment.status == .paid || payment.status == .refunded }

    /// The list can be stale, so the payment is asked for once on entry; one that still waits for the
    /// payer is asked for again until it is decided. A failed call keeps what the list gave.
    func refresh() async {
        while !Task.isCancelled {
            if let fresh = try? await api.payment(id: payment.id) { show(fresh) }
            if payment.status.isFinal { return }
            try? await Task.sleep(for: pollInterval)
        }
    }

    func refund() async {
        guard canRefund, !isRefunding else { return }
        isRefunding = true
        defer { isRefunding = false }
        do throws(APIError) {
            show(try await api.refund(paymentID: payment.id))
        } catch {
            // An error does not say whether the bank refunded: ask what the payment is now.
            let fresh = try? await api.payment(id: payment.id)
            if let fresh { show(fresh) }
            // FAILED_PRECONDITION: the status changed under the screen, which now shows it. Nothing to report.
            if case .notAllowedNow = error { return }
            guard payment.status != .refunded else { return }
            // Without an answer nobody knows what happened to the money: do not claim that nothing was refunded.
            refundFailure = fresh == nil ? error.advice : "Nothing was refunded. Try again."
        }
    }

    private func show(_ fresh: MerchantPayment) {
        guard fresh != payment else { return }
        payment = fresh
        onChange(fresh)
    }
}
