/// What became of a JCC screen the customer was sent to. It never says how the card or the
/// payment ended: only the backend knows (AccountService.GetAccount, PaymentService.GetPayment).
public enum JCCOutcome: Sendable, Equatable {
    /// JCC is done with the customer, or we cannot tell: ask the backend.
    /// `bankMessage` is JCC's text for the customer when it refused the card.
    case finished(bankMessage: String?)
    /// The customer closed the screen before sending anything.
    case cancelled
}

/// The two screens that are JCC's, not ours. The app's only door to them, so tests fake it.
@MainActor
public protocol JCCScreens: Sendable {
    /// c06 "Add card": JCC's card form for `StartCardLinkResponse.jcc_order_id`.
    func addCard(orderID: String) async -> JCCOutcome
    /// The bank's 3-D Secure check of a payment that waits with CONFIRMATION_REASON_THREE_DS,
    /// for `Payment.jcc_order_id`.
    func passThreeDSecure(orderID: String) async -> JCCOutcome
}
