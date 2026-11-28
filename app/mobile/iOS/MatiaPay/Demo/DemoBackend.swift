#if DEBUG
import Foundation
import MatiaPayAPI
import MatiaPayProto
import SwiftProtobuf

/// One payment as the demo backend keeps it; each mode gets its own view of it.
struct DemoPayment: Equatable, Sendable {
    var id: String
    var amountMinor: Int64
    var status: PaymentStatus
    var declineReason = DeclineReason.unspecified
    var customerName = ""
    var merchantName = "Café Lemon"
    var createdAt: Date
    var confirmationReason = ConfirmationReason.unspecified
    var jccOrderID = ""
    /// False for a payment of another payer: the demo customer does not see it.
    var isDemoCustomers = true

    var merchantView: MerchantPayment {
        .with {
            $0.id = id
            $0.amount = Money(minor: amountMinor)
            $0.status = status
            $0.declineReason = declineReason
            $0.customerDisplayName = customerName
            $0.createdAt = Google_Protobuf_Timestamp(date: createdAt)
        }
    }

    var customerView: CustomerPayment {
        .with {
            $0.id = id
            $0.amount = Money(minor: amountMinor)
            $0.status = status
            $0.merchantName = merchantName
            $0.createdAt = Google_Protobuf_Timestamp(date: createdAt)
            $0.confirmationReason = status == .awaitingConfirmation ? confirmationReason : .unspecified
            $0.jccOrderID = status == .awaitingConfirmation ? jccOrderID : ""
        }
    }
}

/// The backend of the simulator, previews and UI tests: both modes' calls over one in-memory state,
/// so a payment started in merchant mode shows up in customer mode. It follows app/backend/core where
/// a screen can see the difference; the knobs below pick the paths a test needs.
@MainActor
final class DemoBackend: MerchantAPI, CustomerAPI {
    enum Call: Hashable, Sendable {
        case startPayment, submitEvidence, merchantPayment, merchantPayments, refund
        case account, giveConsent, submitIDDocument, submitSelfie, startCardLink, removeCard, deleteFaceData
        case customerPayments, customerPayment, confirmPayment
    }

    enum EvidenceOutcome: Equatable, Sendable {
        case paid
        /// Waits for the payer's own confirmation (c08).
        case stepUp
        /// Waits for the bank's 3-D Secure check in the payer's app.
        case threeDS
        case declined(DeclineReason)
    }

    // MARK: Knobs

    /// A call listed here fails with the error, every time, until the entry is removed.
    var failures: [Call: APIError] = [:]
    /// How long every call takes.
    var delay = Duration.milliseconds(300)
    var evidenceOutcome = EvidenceOutcome.paid
    var gesture = WireGesture.victory
    var challengeSeconds: TimeInterval = 10
    var idDocumentResult = StepStatus.accepted
    var selfieResult = StepStatus.accepted
    /// How many GetAccount calls after the card form closes until the card shows up.
    var accountCallsUntilCardShows = 1
    var pageSize = 20

    // MARK: State

    var account = Account()
    /// Newest first.
    var payments: [DemoPayment] = []
    var calls: [Call] = []
    private var cardLinkCountdown: Int?
    private var cardFormIsOpen = false
    private var nextNumber = 2292

    // MARK: Merchant

    func startPayment(amount: Money) async throws(APIError) -> StartedPayment {
        try await step(.startPayment)
        guard amount.amountMinor > 0 else { throw .invalidRequest("amount must be more than zero") }
        let payment = DemoPayment(id: "MP-7Q4K-\(nextNumber)", amountMinor: amount.amountMinor, status: .awaitingEvidence, createdAt: .now)
        nextNumber += 1
        payments.insert(payment, at: 0)
        return StartedPayment(payment: payment.merchantView, gesture: gesture, expiresAt: Date.now.addingTimeInterval(challengeSeconds))
    }

    func submitEvidence(paymentID: String, evidence: PaymentEvidence) async throws(APIError) -> MerchantPayment {
        try await step(.submitEvidence)
        let index = try index(of: paymentID)
        // A payment is decided once: a second call returns the first decision.
        guard payments[index].status == .awaitingEvidence else { return payments[index].merchantView }
        switch evidenceOutcome {
        case .paid:
            payments[index].status = .paid
            payments[index].customerName = account.displayName.isEmpty ? "Anna K." : account.displayName
        case .stepUp:
            payments[index].status = .awaitingConfirmation
            payments[index].confirmationReason = .faceStepUp
        case .threeDS:
            payments[index].status = .awaitingConfirmation
            payments[index].confirmationReason = .threeDs
            payments[index].jccOrderID = "demo-3ds-\(paymentID)"
        case .declined(let reason):
            payments[index].status = .declined
            payments[index].declineReason = reason
        }
        return payments[index].merchantView
    }

    func payment(id: String) async throws(APIError) -> MerchantPayment {
        try await step(.merchantPayment)
        return payments[try index(of: id)].merchantView
    }

    func payments(pageToken: String) async throws(APIError) -> Page<MerchantPayment> {
        try await step(.merchantPayments)
        return page(payments.map(\.merchantView), from: pageToken)
    }

    func refund(paymentID: String) async throws(APIError) -> MerchantPayment {
        try await step(.refund)
        let index = try index(of: paymentID)
        switch payments[index].status {
        case .paid: payments[index].status = .refunded
        case .refunded: break
        default: throw .notAllowedNow("only a paid payment can be refunded")
        }
        return payments[index].merchantView
    }

    // MARK: Customer

    func account() async throws(APIError) -> Account {
        try await step(.account)
        if let countdown = cardLinkCountdown {
            cardLinkCountdown = countdown - 1
            if countdown <= 1 {
                cardLinkCountdown = nil
                account.card = .with { $0.maskedNumber = "4111**1111" }
            }
        }
        account.facePayEnabled = account.idDocument == .accepted && account.face == .accepted && account.hasCard
        return account
    }

    func giveConsent(textVersion: String) async throws(APIError) {
        try await step(.giveConsent)
        account.consentGiven = true
    }

    func submitIDDocument(mrz: String, image: Data) async throws(APIError) -> StepStatus {
        try await step(.submitIDDocument)
        guard account.consentGiven else { throw .notAllowedNow("give consent first") }
        account.idDocument = idDocumentResult
        if idDocumentResult == .accepted { account.displayName = "Anna K." }
        return idDocumentResult
    }

    func submitSelfie(frames: [Data]) async throws(APIError) -> StepStatus {
        try await step(.submitSelfie)
        guard account.idDocument == .accepted else { throw .notAllowedNow("submit the ID document first") }
        account.face = selfieResult
        return selfieResult
    }

    func startCardLink() async throws(APIError) -> String {
        try await step(.startCardLink)
        guard account.face == .accepted else { throw .notAllowedNow("finish the selfie first") }
        guard !account.hasCard else { throw .notAllowedNow("a card is linked already") }
        cardFormIsOpen = true
        return "demo-card-order"
    }

    /// What JCC's card form does when the customer finishes it: the card shows up in GetAccount soon after.
    func finishCardForm() {
        guard cardFormIsOpen else { return }
        cardFormIsOpen = false
        cardLinkCountdown = accountCallsUntilCardShows
    }

    func removeCard() async throws(APIError) {
        try await step(.removeCard)
        account.clearCard()
        account.facePayEnabled = false
    }

    func deleteFaceData() async throws(APIError) {
        try await step(.deleteFaceData)
        // Enrolment goes back to before the ID document; consent, name and card stay (tech 0018).
        account.idDocument = .notStarted
        account.face = .notStarted
        account.facePayEnabled = false
    }

    func payments(pageToken: String) async throws(APIError) -> Page<CustomerPayment> {
        try await step(.customerPayments)
        return page(customersPayments.map(\.customerView), from: pageToken)
    }

    func payment(id: String) async throws(APIError) -> CustomerPayment {
        try await step(.customerPayment)
        guard let payment = customersPayments.first(where: { $0.id == id }) else { throw .notFound }
        return payment.customerView
    }

    func confirmPayment(id: String, approve: Bool) async throws(APIError) -> CustomerPayment {
        try await step(.confirmPayment)
        let index = try index(of: id)
        // Only our own step-up is answered here; the bank's check is not ours to answer (tech 0020).
        if payments[index].status == .awaitingConfirmation, payments[index].confirmationReason == .faceStepUp {
            payments[index].status = approve ? .paid : .declined
            payments[index].declineReason = approve ? .unspecified : .rejectedByPayer
            if approve { payments[index].customerName = account.displayName }
        }
        return payments[index].customerView
    }

    /// What the bank's 3-D Secure check does to a payment that waits for it.
    func finishThreeDS(orderID: String, passed: Bool) {
        guard let index = payments.firstIndex(where: { $0.jccOrderID == orderID && $0.status == .awaitingConfirmation }) else { return }
        payments[index].status = passed ? .paid : .declined
        payments[index].declineReason = passed ? .unspecified : .cardDeclined
    }

    // MARK: Helpers

    /// The demo customer sees what waits for them and what was charged, or is being charged, to their card.
    private var customersPayments: [DemoPayment] {
        payments.filter { $0.isDemoCustomers && $0.status != .awaitingEvidence && !($0.status == .declined && $0.declineReason == .notRecognised) }
    }

    private func step(_ call: Call) async throws(APIError) {
        calls.append(call)
        try? await Task.sleep(for: delay)
        if Task.isCancelled { throw .cancelled }
        if let failure = failures[call] { throw failure }
    }

    private func index(of id: String) throws(APIError) -> Int {
        guard let index = payments.firstIndex(where: { $0.id == id }) else { throw .notFound }
        return index
    }

    private func page<Item>(_ all: [Item], from token: String) -> Page<Item> {
        let start = min(Int(token) ?? 0, all.count)
        let end = min(start + pageSize, all.count)
        return Page(items: Array(all[start..<end]), nextPageToken: end < all.count ? "\(end)" : "")
    }
}

extension DemoBackend {
    /// An account that finished enrolment: face pay on, card linked.
    static let enrolledAccount: Account = .with {
        $0.displayName = "Anna K."
        $0.consentGiven = true
        $0.idDocument = .accepted
        $0.face = .accepted
        $0.card = .with { $0.maskedNumber = "4111**1111" }
        $0.facePayEnabled = true
    }

    /// A few payments of the last days, newest first, as the mocks draw them.
    static func samplePayments(now: Date = .now) -> [DemoPayment] {
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        return [
            DemoPayment(id: "MP-7Q4K-2291", amountMinor: 1250, status: .paid, customerName: "Anna K.", createdAt: ago(0.1)),
            DemoPayment(id: "MP-7Q4K-2290", amountMinor: 480, status: .paid, customerName: "Marios P.", createdAt: ago(1), isDemoCustomers: false),
            DemoPayment(id: "MP-7Q4K-2289", amountMinor: 2390, status: .declined, declineReason: .notRecognised, createdAt: ago(2), isDemoCustomers: false),
            DemoPayment(id: "MP-7Q4K-2288", amountMinor: 3600, status: .refunded, customerName: "Anna K.", createdAt: ago(26)),
            DemoPayment(id: "MP-7Q4K-2287", amountMinor: 895, status: .paid, customerName: "Elena S.", createdAt: ago(27), isDemoCustomers: false),
            DemoPayment(id: "MP-7Q4K-2286", amountMinor: 6400, status: .declined, declineReason: .cardDeclined, customerName: "Anna K.", createdAt: ago(50)),
        ]
    }
}
#endif
