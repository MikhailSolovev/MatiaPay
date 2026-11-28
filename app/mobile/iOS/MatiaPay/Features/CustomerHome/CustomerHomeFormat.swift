import Foundation
import MatiaPayAPI

/// The words c08-c10 show for a payment. Amounts and times follow the phone's settings, like `Money.formatted()`.
enum CustomerHomeFormat {
    /// The payments of one calendar day, a card of c10 with its header.
    struct DaySection: Equatable, Identifiable {
        /// Start of the day; nil for payments the server sent no time for.
        var day: Date?
        var payments: [CustomerPayment]

        var id: Date { day ?? .distantPast }
    }

    /// Splits a newest-first list into days. A status this app version cannot name is left out.
    static func sections(of payments: [CustomerPayment], calendar: Calendar = .current) -> [DaySection] {
        var sections: [DaySection] = []
        for payment in payments where payment.status.isListed {
            let day = payment.createdDate.map { calendar.startOfDay(for: $0) }
            if let last = sections.indices.last, sections[last].day == day {
                sections[last].payments.append(payment)
            } else {
                sections.append(DaySection(day: day, payments: [payment]))
            }
        }
        return sections
    }

    /// "Today", "Yesterday", then the date ("26 Nov 2026").
    static func dayTitle(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: now)).day {
        case 0: "Today"
        case 1: "Yesterday"
        default: day.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    /// "12:41".
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "Today, 12:41".
    static func dayAndTime(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        "\(dayTitle(date, now: now, calendar: calendar)), \(time(date))"
    }

    /// How old a waiting payment is: "just now", "1 min ago".
    static func age(of date: Date, now: Date = .now) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "just now" : "\(minutes) min ago"
    }

    /// "Visa •••• 1111" from "411111**1111". The brand is a guess from the first digit; nil without four last digits.
    static func cardLabel(maskedNumber: String) -> String? {
        let last = maskedNumber.suffix(4)
        guard last.count == 4, last.allSatisfy(\.isNumber) else { return nil }
        let brand = switch maskedNumber.first {
        case "4": "Visa"
        case "5", "2": "Mastercard"
        default: "Card"
        }
        return "\(brand) •••• \(last)"
    }

    /// "42.00 euros" for VoiceOver.
    static func spokenAmount(_ amount: Money) -> String {
        amount.decimal.formatted(.currency(code: amount.currency).presentation(.fullName))
    }
}

extension PaymentStatus {
    /// False for a status this app version cannot name: such a row is left out of c10.
    var isListed: Bool {
        switch self {
        case .unspecified, .UNRECOGNIZED: false
        case .awaitingEvidence, .awaitingConfirmation, .paid, .declined, .refunded: true
        }
    }

    /// The chip under the amount of a c10 row. A paid payment has none.
    var historyChip: (title: String, tone: StatusChip.Tone)? {
        switch self {
        case .refunded: ("Refunded", .neutral)
        case .declined: ("Declined", .error)
        case .awaitingConfirmation, .awaitingEvidence: ("Waiting", .neutral)
        case .paid, .unspecified, .UNRECOGNIZED: nil
        }
    }
}
