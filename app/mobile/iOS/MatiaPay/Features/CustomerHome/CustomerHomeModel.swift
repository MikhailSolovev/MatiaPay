import Foundation
import MatiaPayAPI
import Observation

/// c10 and what opens from it: the history, the watch for a payment that waits for the customer
/// (there are no pushes, product decision 0012), the answer to it (c08, then c09) and the two
/// account actions of the "..." menu.
@MainActor
@Observable
final class CustomerHomeModel {
    enum Phase: Equatable {
        case loading
        case loaded
        /// The first load failed; nothing to show yet.
        case failed(APIError)
    }

    /// c08: the payment that waits and what is being done about it.
    struct Confirmation: Equatable, Identifiable {
        enum Step: Equatable {
            /// Waits for a tap.
            case ready
            /// ConfirmPayment is on its way, or the card payment it started is.
            case sending(approve: Bool)
            /// The bank's screen is up, or its result is on its way.
            case threeDS
        }

        var payment: CustomerPayment
        var step = Step.ready
        /// The last try did not get through; the same button sends it again.
        var error: APIError?

        var id: String { payment.id }
        var isBusy: Bool { step != .ready }
    }

    enum AccountAction: Equatable, Identifiable {
        case removeCard, deleteFaceData

        var id: Self { self }
    }

    private let session: CustomerSession
    private let api: any CustomerAPI
    private let jcc: any JCCScreens
    private let pollInterval: Duration
    private let settleInterval: Duration
    private let settleAttempts: Int

    private(set) var phase = Phase.loading
    /// Newest first, every page loaded so far.
    private(set) var payments: [CustomerPayment] = []
    private(set) var isLoadingMore = false
    /// A refresh or a next page failed; the list on screen stays.
    private(set) var refreshError: APIError?
    private(set) var confirmation: Confirmation?
    /// c09: the payment that just went through.
    private(set) var done: CustomerPayment?
    private(set) var runningAction: AccountAction?
    /// The action that failed, for the alert that offers it again.
    var failedAction: AccountAction?

    private var nextPageToken = ""
    /// "payment id + why it waits" of every request c08 was opened for. A request comes up by itself
    /// once: after an approval the backend keeps reporting the payment as waiting until the card
    /// payment ends, and a sheet the customer swiped away must stay away.
    private var raised: Set<String> = []

    /// - Parameters:
    ///   - pollInterval: between two looks for a waiting payment while home is on screen.
    ///   - settleInterval: between two GetPayment calls while a card payment or the bank's check ends.
    ///   - settleAttempts: how many of those calls before giving up (about 150 s).
    init(
        session: CustomerSession,
        api: any CustomerAPI,
        jcc: any JCCScreens,
        pollInterval: Duration = .seconds(3),
        settleInterval: Duration = .seconds(2),
        settleAttempts: Int = 75
    ) {
        self.session = session
        self.api = api
        self.jcc = jcc
        self.pollInterval = pollInterval
        self.settleInterval = settleInterval
        self.settleAttempts = settleAttempts
    }

    var hasMore: Bool { !nextPageToken.isEmpty }

    // MARK: History

    /// Runs while home is on screen and the app is active: the first load, then a look at the
    /// newest payments every `pollInterval`.
    func watch() async {
        if phase == .loading { await reload() } else { await poll() }
        // Sleep throws when the task is cancelled (the app left the foreground or home went away): the watch ends.
        while (try? await Task.sleep(for: pollInterval)) != nil {
            await poll()
        }
    }

    /// The first load, "Try again" and pull to refresh: the first page replaces the list.
    func reload() async {
        if phase != .loaded { phase = .loading }
        do {
            let page = try await api.payments(pageToken: "")
            payments = await upToDate(page.items)
            nextPageToken = page.nextPageToken
            phase = .loaded
            refreshError = nil
            raiseWaiting()
        } catch {
            guard error != .cancelled else { return }
            if phase == .loaded { refreshError = error } else { phase = .failed(error) }
        }
    }

    /// One look for news: the first page, merged into the top of the list. A failed look is not
    /// shown, the next one comes in a moment.
    func poll() async {
        guard phase == .loaded, let page = try? await api.payments(pageToken: "") else { return }
        let listed = await upToDate(page.items)
        let known = Dictionary(payments.map { ($0.id, $0) }) { first, _ in first }
        let fresh = listed.map { payment in
            // An answer that came back while this look was on its way is newer than the look.
            if let known = known[payment.id], known.status.isFinal, !payment.status.isFinal { known } else { payment }
        }
        let freshIDs = Set(fresh.map(\.id))
        payments = fresh + payments.filter { !freshIDs.contains($0.id) }
        refreshError = nil

        // The payment on c08 moved on without an answer from here, e.g. its two minutes ran out.
        if let confirmation, !confirmation.isBusy,
           let current = payments.first(where: { $0.id == confirmation.id }), current != confirmation.payment {
            resolve(current)
        }
        raiseWaiting()
    }

    /// The end of the list came on screen.
    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await api.payments(pageToken: nextPageToken)
            let items = await upToDate(page.items)
            // A payment made since the first page moved every later one down by a row.
            let known = Set(payments.map(\.id))
            payments += items.filter { !known.contains($0.id) }
            nextPageToken = page.nextPageToken
        } catch {
            switch error {
            case .cancelled: break
            // The server does not know the token any more: start again from the top.
            case .invalidRequest: await reload()
            default: refreshError = error
            }
        }
    }

    // MARK: c08, c09

    /// A tap on a waiting row: c08 again after it was swiped away.
    func open(_ payment: CustomerPayment) {
        guard payment.needsAnswer, confirmation == nil else { return }
        raised.insert(payment.requestKey)
        confirmation = Confirmation(payment: payment)
    }

    /// The sheet was swiped away. That is no answer: the payment keeps waiting and its row opens c08 again.
    func dismissConfirmation() {
        confirmation = nil
    }

    /// c08 "Confirm payment" and "This wasn't me". Safe to send again: the first answer stays.
    func answer(approve: Bool) async {
        guard let payment = confirmation?.payment, confirmation?.isBusy == false else { return }
        confirmation?.step = .sending(approve: approve)
        confirmation?.error = nil
        do {
            let answered = try await api.confirmPayment(id: payment.id, approve: approve)
            // After an approval the card payment can still be on its way, and the bank can ask for its own check.
            resolve(try await followed(answered) { $0.status.isFinal || $0.confirmationReason == .threeDs })
        } catch {
            failConfirmation(error)
        }
    }

    /// c08 "Confirm payment" for a payment the bank checks itself (3-D Secure). ConfirmPayment does nothing
    /// for it, and JCC's screen does not say how it ended: only GetPayment does.
    func passThreeDSecure() async {
        guard let payment = confirmation?.payment, confirmation?.isBusy == false, payment.confirmationReason == .threeDs else { return }
        confirmation?.step = .threeDS
        confirmation?.error = nil
        guard case .finished = await jcc.passThreeDSecure(orderID: payment.jccOrderID) else {
            // Closed without an answer: the payment still waits and the button is there again.
            confirmation?.step = .ready
            return
        }
        do {
            resolve(try await followed(payment) { $0.status.isFinal })
        } catch {
            failConfirmation(error)
        }
    }

    /// c09 "Done".
    func closeDone() {
        done = nil
    }

    // MARK: "..." menu

    /// "Remove card" and "Delete my face data", after the customer confirmed the dialog. Either one
    /// turns face pay off, so the session moves the customer back to enrolment.
    func perform(_ action: AccountAction) async {
        guard runningAction == nil else { return }
        runningAction = action
        defer { runningAction = nil }
        do {
            switch action {
            case .removeCard: try await api.removeCard()
            case .deleteFaceData: try await api.deleteFaceData()
            }
            await session.accountChanged()
        } catch {
            if error != .cancelled { failedAction = action }
        }
    }

    // MARK: Helpers

    /// The lists return stored state. Only GetPayment moves a waiting payment on, e.g. declines one
    /// nobody answered in time, so every waiting row is asked for once more.
    private func upToDate(_ items: [CustomerPayment]) async -> [CustomerPayment] {
        var items = items
        for index in items.indices where items[index].status == .awaitingConfirmation || items[index].status == .awaitingEvidence {
            if let current = try? await api.payment(id: items[index].id) { items[index] = current }
        }
        return items
    }

    /// Opens c08 for the newest payment that waits for the customer and was not on c08 yet.
    private func raiseWaiting() {
        guard confirmation == nil, done == nil,
              let waiting = payments.first(where: { $0.needsAnswer && !raised.contains($0.requestKey) }) else { return }
        raised.insert(waiting.requestKey)
        confirmation = Confirmation(payment: waiting)
    }

    /// Asks GetPayment every `settleInterval` until `isSettled`. A failed call is tried again: an
    /// error here says nothing about the payment.
    private func followed(_ payment: CustomerPayment, until isSettled: (CustomerPayment) -> Bool) async throws(APIError) -> CustomerPayment {
        var payment = payment
        var attempts = 0
        while !isSettled(payment) {
            guard attempts < settleAttempts else { throw .timedOut }
            if attempts > 0 { try? await Task.sleep(for: settleInterval) }
            attempts += 1
            do {
                payment = try await api.payment(id: payment.id)
            } catch {
                if error == .cancelled { throw error }
            }
        }
        return payment
    }

    /// Takes the newest state of the payment on c08. A final one closes the sheet, a paid one opens
    /// c09; one that waits for the other reason (the bank's check after our own) stays on c08.
    private func resolve(_ payment: CustomerPayment) {
        if let index = payments.firstIndex(where: { $0.id == payment.id }) { payments[index] = payment }
        guard !payment.status.isFinal else {
            confirmation = nil
            if payment.status == .paid { done = payment }
            return
        }
        raised.insert(payment.requestKey)
        confirmation = Confirmation(payment: payment)
    }

    private func failConfirmation(_ error: APIError) {
        confirmation?.step = .ready
        if error != .cancelled { confirmation?.error = error }
    }
}

extension CustomerPayment {
    /// Waits for the customer: for the answer on c08, or for the bank's 3-D Secure check.
    var needsAnswer: Bool {
        status == .awaitingConfirmation && (confirmationReason == .faceStepUp || confirmationReason == .threeDs)
    }

    fileprivate var requestKey: String { "\(id) \(confirmationReason.rawValue)" }
}
