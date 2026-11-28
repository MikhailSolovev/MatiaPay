import Foundation
import MatiaPayAPI
import Observation

/// One calendar day of m08.
struct TransactionsDay: Equatable, Identifiable {
    /// Midnight of the day.
    var day: Date
    /// nil for today: its rows sit under the screen title "Today", as drawn.
    var title: String?
    var payments: [MerchantPayment]

    var id: Date { day }
}

/// The summary card of m08: the paid payments of today.
struct TransactionsToday: Equatable {
    var amount = Money(minor: 0)
    var count = 0
}

/// m08: the merchant's payments, newest first, page by page.
@MainActor
@Observable
final class TransactionsModel {
    enum Phase: Equatable {
        case loading
        case loaded
        /// The first load failed: there is no list to show.
        case failed(APIError)
    }

    private(set) var phase = Phase.loading
    /// Newest first; only the payments m08 shows.
    private(set) var payments: [MerchantPayment] = []
    /// A refresh or a next page that failed while the list stays on screen.
    private(set) var refreshError: APIError?
    /// Empty when the last page is loaded.
    private(set) var nextPageToken = ""

    private let api: any MerchantAPI
    private let now: () -> Date
    private let calendar: Calendar

    init(api: any MerchantAPI, now: @escaping () -> Date = { .now }, calendar: Calendar = .current) {
        self.api = api
        self.now = now
        self.calendar = calendar
    }

    var days: [TransactionsDay] {
        let today = now()
        // shortcut: a payment without a date lands in a day of its own at the end; the backend always sets the date.
        let byDay = Dictionary(grouping: payments) { calendar.startOfDay(for: $0.createdDate ?? .distantPast) }
        return byDay.keys.sorted(by: >).map { day in
            TransactionsDay(
                day: day,
                title: calendar.isDate(day, inSameDayAs: today) ? nil : TransactionText.day(day, now: today, calendar: calendar),
                payments: byDay[day] ?? []
            )
        }
    }

    /// No call returns a total, so it is added up here: paid payments created today on this phone's
    /// calendar. A refunded payment is in neither number.
    var today: TransactionsToday {
        let today = now()
        return payments.reduce(into: TransactionsToday()) { total, payment in
            guard payment.status == .paid, let date = payment.createdDate, calendar.isDate(date, inSameDayAs: today) else { return }
            total.amount.amountMinor += payment.amount.amountMinor
            total.count += 1
        }
    }

    /// The first load, a retry and every refresh: the list is replaced from the top.
    func load() async {
        if case .failed = phase { phase = .loading }
        do throws(APIError) {
            var page = try await api.payments(pageToken: "")
            var listed = page.items
            // The total needs every payment of today: go on until a page reaches an older day.
            while !page.nextPageToken.isEmpty, let last = page.items.last?.createdDate, calendar.isDate(last, inSameDayAs: now()) {
                page = try await api.payments(pageToken: page.nextPageToken)
                listed += page.items
            }
            payments = listed.filter(Self.isShown)
            nextPageToken = page.nextPageToken
            phase = .loaded
            refreshError = nil
            await settle(listed)
        } catch {
            // A cancelled load is a screen that went away; the next appearance loads again.
            guard error != .cancelled else { return }
            if phase == .loaded { refreshError = error } else { phase = .failed(error) }
        }
    }

    /// The next page, when the end of the list comes on screen.
    func loadMore() async {
        let token = nextPageToken
        guard !token.isEmpty else { return }
        do throws(APIError) {
            let page = try await api.payments(pageToken: token)
            // A refresh that finished meanwhile replaced the list: this page no longer continues it.
            guard token == nextPageToken else { return }
            payments += page.items.filter(Self.isShown)
            nextPageToken = page.nextPageToken
            await settle(page.items)
        } catch {
            switch error {
            case .cancelled: break
            // The server no longer knows the token: start again from the top.
            case .invalidRequest: await load()
            default: refreshError = error
            }
        }
    }

    /// A payment that m09 refunded or brought up to date.
    func replace(_ payment: MerchantPayment) {
        guard let index = payments.firstIndex(where: { $0.id == payment.id }) else { return }
        payments[index] = payment
    }

    /// A payment without evidence is in progress on the Charge tab or was abandoned, and nothing ever
    /// closes it: m08 leaves it out.
    static func isShown(_ payment: MerchantPayment) -> Bool {
        switch payment.status {
        case .paid, .declined, .refunded, .awaitingConfirmation: true
        case .awaitingEvidence, .unspecified, .UNRECOGNIZED: false
        }
    }

    /// The list returns payments as stored. Only GetPayment moves one that waits for the payer and was
    /// never answered to declined, so each waiting payment is asked for once.
    private func settle(_ listed: [MerchantPayment]) async {
        for payment in listed where payment.status == .awaitingConfirmation {
            if let fresh = try? await api.payment(id: payment.id) { replace(fresh) }
        }
    }
}
