import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

@Suite struct TransactionTextTests {
    private let calendar = Calendar.current
    private let now: Date

    init() throws {
        now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 12, minute: 45)))
    }

    private func ago(hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    @Test func amountsReadAsInTheDesign() {
        #expect([1250, 600, 0, 123_456_789].map { TransactionText.amount(Money(minor: $0)) } == ["€12.50", "€6.00", "€0.00", "€1,234,567.89"])
    }

    @Test func dayAndTime() {
        let texts = [ago(hours: 0.1), ago(hours: 3.5), ago(hours: 26), ago(hours: 50)].map {
            TransactionText.dayAndTime($0, now: now, calendar: calendar)
        }

        #expect(texts == ["Today, 12:39", "Today, 09:15", "Yesterday, 10:45", "25 Nov 2026, 10:45"])
    }

    @Test func aPaymentWithoutADateShowsADash() {
        #expect(TransactionText.dayAndTime(nil, now: now, calendar: calendar) == "—")
        #expect(TransactionText.time(nil, calendar: calendar) == "")
    }

    @Test func paymentsCount() {
        #expect([0, 1, 28].map(TransactionText.count) == ["0 payments", "1 payment", "28 payments"])
    }

    @Test func statusChips() {
        let statuses: [PaymentStatus] = [.paid, .declined, .refunded, .awaitingConfirmation]

        #expect(statuses.map(TransactionText.status) == ["Paid", "Declined", "Refunded", "Waiting"])
    }

    @Test func declineReasons() {
        let reasons: [DeclineReason] = [.notRecognised, .expired, .rejectedByPayer, .cardDeclined, .unspecified]

        #expect(reasons.map(TransactionText.reason) == ["Not recognised", "Timed out", "Rejected by the customer", "Card declined", nil])
    }

    @Test func aRowIsReadWithoutTheDash() {
        let named = DemoPayment(id: "MP-1", amountMinor: 1250, status: .paid, customerName: "Anna K.", createdAt: ago(hours: 0.1)).merchantView
        let unnamed = DemoPayment(id: "MP-2", amountMinor: 600, status: .declined, createdAt: ago(hours: 3.5)).merchantView

        #expect([named, unnamed].map { TransactionText.spoken($0, calendar: calendar) } == ["12:39, Anna K., Paid, €12.50", "09:15, customer unknown, Declined, €6.00"])
        #expect([named, unnamed].map(TransactionText.customer) == ["Anna K.", "—"])
    }
}
