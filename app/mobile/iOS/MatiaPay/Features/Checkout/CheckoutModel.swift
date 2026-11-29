import CaptureCore
import CaptureKit
import Foundation
import MatiaPayAPI
import Observation

/// The till: one sale from the keypad (m01) to its end (m05 or m07).
@MainActor
@Observable
final class CheckoutModel {
    enum State: Equatable {
        /// m01.
        case enteringAmount
        /// m01, StartPayment under way.
        case starting
        /// m02: the popup, until the camera sees a face.
        case turnToCustomer
        /// m03.
        case showGesture
        /// m04: SubmitPaymentEvidence under way, or the card charge has no answer yet.
        case checking
        /// m05.
        case paid(MerchantPayment)
        /// m06: the payer confirms on their own phone (our step-up or the bank's 3-D Secure).
        case confirmOnPhone
        /// m07. `onPayersPhone`: it ended while the payer was asked on their phone (m06).
        case declined(DeclineReason, onPayersPhone: Bool)
        /// The evidence was sent and no answer came: how the payment ended is not known.
        case failed(APIError)
    }

    private(set) var state = State.enteringAmount
    private(set) var amount = CheckoutAmount()
    /// Why the last StartPayment failed: shown inline on m01, and on m07 after "Try again".
    private(set) var startError: APIError?
    var cameraDenied = false
    /// "Try again" on m07: StartPayment for the next attempt is under way.
    private(set) var isRetrying = false

    /// The payment on screen; nil between sales.
    private(set) var payment: MerchantPayment?
    private(set) var gesture = HandGesture.victory
    private(set) var source: (any FrameSource)?
    /// When the payment stops taking evidence, and how long it took evidence for (the countdown of m03).
    private(set) var deadline = Date.distantPast
    private(set) var window: TimeInterval = 0
    private(set) var gate = GestureGate.State.waitingForFace(.noFace)
    /// How often the payer showed another sign in this payment.
    private(set) var wrongGestures = 0
    /// m06: GetPayment failed three times in a row.
    private(set) var connectionLost = false

    /// Sum of today's paid payments; nil until the first load.
    private(set) var todayMinor: Int64?
    /// A payment the payer approved after the merchant stopped waiting for it (m06 "Cancel").
    var lateApproval: MerchantPayment?

    var pollInterval = Duration.seconds(2)
    /// After another sign: time to read the prompt and change the hand. Without it the same hand,
    /// still held up, would use every retry within a second.
    var wrongGesturePause = Duration.seconds(1.5)
    /// The running sale. Tests await its value.
    private(set) var task: Task<Void, Never>?

    private let merchant: any MerchantAPI
    private let capture: CaptureService
    private var evidence: PaymentEvidence?

    static let wrongGestureRetries = 2

    init(merchant: any MerchantAPI, capture: CaptureService) {
        self.merchant = merchant
        self.capture = capture
    }

    // MARK: m01

    @discardableResult
    func press(_ key: CheckoutAmount.Key) -> Bool {
        guard state == .enteringAmount else { return false }
        startError = nil
        return amount.press(key)
    }

    func charge() {
        guard state == .enteringAmount, amount.minor > 0 else { return }
        state = .starting
        task = Task {
            if await open() {
                await run(from: .turnToCustomer)
            } else {
                state = .enteringAmount
            }
        }
    }

    func loadToday() async {
        let midnight = Calendar.current.startOfDay(for: .now)
        var sum: Int64 = 0
        var token = ""
        repeat {
            // A failed load keeps the last known number.
            guard let page = try? await merchant.payments(pageToken: token) else { return }
            for payment in page.items where payment.status == .paid && (payment.createdDate ?? .distantPast) >= midnight {
                sum += payment.amount.amountMinor
            }
            // Newest first: a payment from before midnight ends the day.
            token = page.items.contains { ($0.createdDate ?? .distantPast) < midnight } ? "" : page.nextPageToken
        } while !token.isEmpty
        todayMinor = sum
    }

    // MARK: m02

    /// No evidence was sent. The payment stays AWAITING_EVIDENCE on the server: the contract has no cancel.
    func cancel() {
        guard state == .turnToCustomer else { return }
        task?.cancel()
        payment = nil
        state = .enteringAmount
    }

    // MARK: m05

    func done() {
        guard case .paid = state else { return }
        endSale(clearAmount: true)
        Task { await loadToday() }
    }

    // MARK: m06

    /// Back to m01 with the amount kept. The payer can still approve, so the payment is read until it is final;
    /// that reading is also what makes the server expire it.
    func stopWaiting() {
        guard state == .confirmOnPhone else { return }
        task = nil
        endSale(clearAmount: false)
    }

    // MARK: m07

    /// A payment is decided once: another attempt is a new payment for the same amount.
    func tryAgain() {
        guard case .declined = state, !isRetrying else { return }
        isRetrying = true
        task = Task {
            let opened = await open()
            isRetrying = false
            // The phone already faces the customer.
            if opened { await run(from: .showGesture) }
        }
    }

    func payAnotherWay() {
        guard case .declined = state, !isRetrying else { return }
        endSale(clearAmount: true)
    }

    // MARK: Result unknown

    /// Sends the same evidence again: the server returns its first decision and never charges twice.
    func checkAgain() {
        guard case .failed = state, let evidence else { return }
        task = Task { await submit(evidence) }
    }

    func close() {
        guard case .failed = state else { return }
        endSale(clearAmount: false)
    }

    // MARK: The sale

    /// A new payment for the amount on the keypad. False when it did not start: `cameraDenied` or `startError` says why.
    private func open() async -> Bool {
        startError = nil
        // A new camera per payment: its frame stream ends for good when a capture is cancelled.
        let source = capture.source(.faceWithDepth)
        guard await source.requestAccess() else {
            cameraDenied = true
            return false
        }
        do throws(APIError) {
            let started = try await merchant.startPayment(amount: Money(minor: amount.minor))
            // A newer backend may ask for a sign this app cannot check.
            guard let gesture = HandGesture(started.gesture) else { throw APIError.server(code: "client", message: "unknown gesture") }
            // Both times are the server's, so the phone's clock does not matter.
            window = started.expiresAt.timeIntervalSince(started.payment.createdDate ?? .now)
            deadline = Date.now.addingTimeInterval(window)
            payment = started.payment
            self.gesture = gesture
            self.source = source
            return true
        } catch {
            if error != .cancelled { startError = error }
            return false
        }
    }

    private func run(from first: State) async {
        gate = .waitingForFace(.noFace)
        wrongGestures = 0
        connectionLost = false
        state = first
        if let capture = await captureEvidence() {
            await submit(capture.evidence)
        }
    }

    /// nil when the sale ended here: cancelled, out of time, or the wrong sign too often.
    private func captureEvidence() async -> PaymentCapture? {
        guard let source, let id = payment?.id else { return nil }
        let (evidence, gesture, deadline) = (capture.paymentEvidence, gesture, deadline)
        while true {
            let outcome = await withTaskGroup(of: PaymentCaptureOutcome?.self) { group in
                group.addTask { [weak self] in
                    // A camera that fails counts as time running out.
                    try? await evidence(source, gesture) { [weak self] gate in await self?.gateChanged(gate, paymentID: id) }
                }
                group.addTask {
                    try? await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow))
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            if Task.isCancelled { return nil }
            switch outcome {
            case .captured(let capture):
                return capture
            case .wrongGesture where wrongGestures < Self.wrongGestureRetries:
                // Same payment, same deadline: the prompt is shown again.
                wrongGestures += 1
                try? await Task.sleep(for: wrongGesturePause)
            case .wrongGesture:
                // Nothing was sent, so no money was taken.
                state = .declined(.notRecognised, onPayersPhone: false)
                return nil
            case nil:
                state = .declined(.expired, onPayersPhone: false)
                return nil
            }
        }
    }

    private func gateChanged(_ gate: GestureGate.State, paymentID: String) {
        guard paymentID == payment?.id else { return }
        self.gate = gate
        if state == .turnToCustomer {
            if case .waitingForFace = gate { return }
            state = .showGesture
        }
    }

    private func submit(_ evidence: PaymentEvidence) async {
        guard let id = payment?.id else { return }
        self.evidence = evidence
        state = .checking
        do throws(APIError) {
            await follow(try await merchant.submitEvidence(paymentID: id, evidence: evidence))
        } catch APIError.invalidRequest {
            // The picture could not be read; the charge starts only after that, so no money was taken.
            state = .declined(.notRecognised, onPayersPhone: false)
        } catch {
            state = .failed(error)
        }
    }

    /// Shows what the payment says and reads it again every `pollInterval` until it is final.
    private func follow(_ first: MerchantPayment) async {
        var payment = first
        var failures = 0
        while !show(payment) {
            try? await Task.sleep(for: pollInterval)
            if Task.isCancelled { return }
            do {
                payment = try await merchant.payment(id: payment.id)
                failures = 0
            } catch {
                failures += 1
            }
            if payment.id == self.payment?.id { connectionLost = failures >= 3 }
        }
    }

    /// True when the payment is final.
    private func show(_ payment: MerchantPayment) -> Bool {
        // False after "Stop waiting": the sale left the screen and only a late approval is reported.
        let onScreen = payment.id == self.payment?.id
        switch payment.status {
        case .paid:
            if onScreen { state = .paid(payment) } else { lateApproval = payment }
        case .declined, .refunded:   // refunded cannot happen during a sale
            if onScreen { state = .declined(payment.declineReason, onPayersPhone: state == .confirmOnPhone) }
        case .awaitingConfirmation:
            if onScreen { state = .confirmOnPhone }
        case .awaitingEvidence, .unspecified, .UNRECOGNIZED:
            break   // the card charge is under way: m04 stays
        }
        return payment.status.isFinal
    }

    private func endSale(clearAmount: Bool) {
        if clearAmount { amount = CheckoutAmount() }
        payment = nil
        evidence = nil
        startError = nil
        state = .enteringAmount
    }
}
