import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

@MainActor
@Suite struct TransactionsModelTests {
    private let calendar = Calendar.current
    /// 12:45 on 27 Nov 2026 on this machine's calendar. The sample payments then fall on three days:
    /// three today (two of them paid), two yesterday, one on 25 Nov.
    private let now: Date
    private let demo: Demo
    private var backend: DemoBackend { demo.backend }
    /// What the backend holds, as the merchant sees it, newest first.
    private var listed: [MerchantPayment] { backend.payments.map(\.merchantView) }

    init() throws {
        now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 12, minute: 45)))
        demo = Demo()
        demo.backend.delay = .zero
        demo.backend.payments = DemoBackend.samplePayments(now: now)
    }

    private func makeModel() -> TransactionsModel {
        TransactionsModel(api: backend, now: { [now] in now }, calendar: calendar)
    }

    private func day(_ daysAgo: Int) throws -> Date {
        try #require(calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now)))
    }

    // MARK: Loading and grouping

    @Test func loadGroupsThePaymentsByDayNewestFirst() async throws {
        let model = makeModel()

        await model.load()

        #expect(model.phase == .loaded)
        #expect(model.days == [
            TransactionsDay(day: try day(0), title: nil, payments: Array(listed[0...2])),
            TransactionsDay(day: try day(1), title: "Yesterday", payments: Array(listed[3...4])),
            TransactionsDay(day: try day(2), title: "25 Nov 2026", payments: [listed[5]]),
        ])
    }

    @Test func todayIsThePaidPaymentsOfToday() async {
        // Today also holds a declined payment (sample) and a refunded one; yesterday holds a paid one.
        backend.payments.insert(DemoPayment(id: "MP-REFUNDED", amountMinor: 999, status: .refunded, createdAt: now), at: 0)
        let model = makeModel()

        await model.load()

        #expect(model.today == TransactionsToday(amount: Money(minor: 1730), count: 2))
    }

    @Test func aPaymentWithoutEvidenceIsLeftOut() async {
        let shown = listed
        backend.payments.insert(DemoPayment(id: "MP-STARTED", amountMinor: 700, status: .awaitingEvidence, createdAt: now), at: 0)
        let model = makeModel()

        await model.load()

        #expect(model.payments == shown)
    }

    @Test func aWaitingPaymentIsAskedForOnce() async {
        backend.payments.insert(DemoPayment(id: "MP-WAITING", amountMinor: 700, status: .awaitingConfirmation, createdAt: now), at: 0)
        let model = makeModel()

        await model.load()

        #expect(backend.calls == [.merchantPayments, .merchantPayment])
        #expect(model.payments == listed)
    }

    @Test func emptyList() async {
        backend.payments = []
        let model = makeModel()

        await model.load()

        #expect(model.phase == .loaded)
        #expect(model.days == [])
        #expect(model.today == TransactionsToday())
    }

    // MARK: Paging

    @Test func loadGoesOnUntilTodayIsCompleteThenPagesOnDemand() async {
        backend.pageSize = 2
        let model = makeModel()

        // Page one is all of today, so the total is not known yet; page two reaches yesterday.
        await model.load()
        #expect(model.payments == Array(listed[0..<4]))
        #expect(model.nextPageToken == "4")
        #expect(model.today == TransactionsToday(amount: Money(minor: 1730), count: 2))

        await model.loadMore()
        #expect(model.payments == listed)
        #expect(model.nextPageToken == "")

        // Nothing is left to ask for.
        await model.loadMore()
        #expect(backend.calls == [.merchantPayments, .merchantPayments, .merchantPayments])
    }

    @Test func aFailedNextPageKeepsTheList() async {
        backend.pageSize = 2
        let model = makeModel()
        await model.load()
        backend.failures[.merchantPayments] = .unavailable("connection refused")

        await model.loadMore()

        #expect(model.phase == .loaded)
        #expect(model.payments == Array(listed[0..<4]))
        #expect(model.refreshError == .unavailable("connection refused"))
    }

    @Test func aTokenTheServerNoLongerKnowsStartsAgainFromTheTop() async {
        backend.pageSize = 2
        let model = makeModel()
        await model.load()
        backend.failures[.merchantPayments] = .invalidRequest("page token is not valid")

        await model.loadMore()

        // Two pages of the first load, the refused page, then the first page again.
        #expect(backend.calls == [.merchantPayments, .merchantPayments, .merchantPayments, .merchantPayments])
        #expect(model.payments == Array(listed[0..<4]))
    }

    // MARK: Refresh

    @Test func refreshShowsAPaymentJustTaken() async {
        let model = makeModel()
        await model.load()
        backend.payments.insert(DemoPayment(id: "MP-NEW", amountMinor: 500, status: .paid, createdAt: now), at: 0)

        await model.load()

        #expect(model.payments == listed)
        #expect(model.today == TransactionsToday(amount: Money(minor: 2230), count: 3))
    }

    @Test func aFailedFirstLoadCanBeTriedAgain() async {
        backend.failures[.merchantPayments] = .unavailable("connection refused")
        let model = makeModel()

        await model.load()
        #expect(model.phase == .failed(.unavailable("connection refused")))

        backend.failures = [:]
        await model.load()
        #expect(model.phase == .loaded)
        #expect(model.payments == listed)
    }

    @Test func aFailedRefreshKeepsTheList() async {
        let model = makeModel()
        await model.load()
        backend.failures[.merchantPayments] = .timedOut

        await model.load()
        #expect(model.phase == .loaded)
        #expect(model.payments == listed)
        #expect(model.refreshError == .timedOut)

        backend.failures = [:]
        await model.load()
        #expect(model.refreshError == nil)
    }

    @Test func replaceUpdatesTheRowAndTheTotal() async {
        let model = makeModel()
        await model.load()
        var refunded = listed[0]
        refunded.status = .refunded

        model.replace(refunded)

        #expect(model.payments == [refunded] + listed[1...])
        #expect(model.today == TransactionsToday(amount: Money(minor: 480), count: 1))
    }
}
