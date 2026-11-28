import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

@MainActor
@Suite struct CustomerHomeFormatTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
    /// 26 Nov 2026, 12:00 GMT.
    private let now = Date(timeIntervalSince1970: 1_795_694_400)

    private func payment(_ id: String, _ status: PaymentStatus, hoursAgo: Double) -> CustomerPayment {
        DemoPayment(id: id, amountMinor: 1250, status: status, createdAt: now.addingTimeInterval(-hoursAgo * 3600)).customerView
    }

    @Test func splitsTheListIntoDaysAndLeavesOutUnknownStatuses() {
        let today = [payment("a", .paid, hoursAgo: 1), payment("b", .awaitingConfirmation, hoursAgo: 2)]
        let yesterday = [payment("d", .refunded, hoursAgo: 20), payment("e", .declined, hoursAgo: 30)]

        let sections = CustomerHomeFormat.sections(of: today + [payment("c", .unspecified, hoursAgo: 3)] + yesterday, calendar: calendar)

        #expect(sections == [
            CustomerHomeFormat.DaySection(day: calendar.startOfDay(for: now), payments: today),
            CustomerHomeFormat.DaySection(day: calendar.startOfDay(for: now.addingTimeInterval(-86400)), payments: yesterday),
        ])
    }

    @Test func namesTodayAndYesterday() {
        let titles = [0, 13, 24, 36].map { CustomerHomeFormat.dayTitle(now.addingTimeInterval(-$0 * 3600), now: now, calendar: calendar) }

        #expect(titles == ["Today", "Yesterday", "Yesterday", "Yesterday"])
    }

    @Test func tellsHowOldAWaitingPaymentIs() {
        let ages = [0, 59, 60, 185].map { CustomerHomeFormat.age(of: now.addingTimeInterval(-$0), now: now) }

        #expect(ages == ["just now", "just now", "1 min ago", "3 min ago"])
    }

    @Test func labelsTheCardByItsFirstAndLastDigits() {
        let labels = ["411111**1111", "4111**1111", "5555**4444", "2221**0009", "3782**0005", "", "12"].map(CustomerHomeFormat.cardLabel)

        #expect(labels == ["Visa •••• 1111", "Visa •••• 1111", "Mastercard •••• 4444", "Mastercard •••• 0009", "Card •••• 0005", nil, nil])
    }

    @Test func chipsOfTheHistoryRows() {
        let chips = [PaymentStatus.paid, .refunded, .declined, .awaitingConfirmation, .awaitingEvidence].map { $0.historyChip?.title }

        #expect(chips == [nil, "Refunded", "Declined", "Waiting", "Waiting"])
    }
}
