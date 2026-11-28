import Foundation
import MatiaPayAPI

/// The words and number formats of m08 and m09.
enum TransactionText {
    // English formats whatever the phone's region is: every text of the app is English and the designs
    // read "€12.50" and "12:41". With the phone's own locale the same amount can read "12,50 €".
    private static let moneyLocale = Locale(identifier: "en_IE")
    private static let dateLocale = Locale(identifier: "en_GB")

    /// "€12.50"
    static func amount(_ money: Money) -> String {
        money.formatted(locale: moneyLocale)
    }

    /// "12:41"; empty for a payment without a date.
    static func time(_ date: Date?, calendar: Calendar = .current) -> String {
        date?.formatted(style(calendar).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) ?? ""
    }

    /// "Today", "Yesterday", then "26 Nov 2026".
    static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday" }
        return date.formatted(style(calendar).day().month(.abbreviated).year())
    }

    /// "Today, 12:41"; "—" for a payment without a date.
    static func dayAndTime(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date else { return noValue }
        return "\(day(date, now: now, calendar: calendar)), \(time(date, calendar: calendar))"
    }

    /// "1 payment", "28 payments"
    static func count(_ count: Int) -> String {
        count == 1 ? "1 payment" : "\(count) payments"
    }

    /// The chip text.
    static func status(_ status: PaymentStatus) -> String {
        switch status {
        case .paid: "Paid"
        case .declined: "Declined"
        case .refunded: "Refunded"
        case .awaitingEvidence, .awaitingConfirmation: "Waiting"
        case .unspecified, .UNRECOGNIZED: ""
        }
    }

    /// Why a payment was declined, as coarse as the contract gives it; nil when it gives none.
    static func reason(_ reason: DeclineReason) -> String? {
        switch reason {
        case .notRecognised: "Not recognised"
        case .expired: "Timed out"
        case .rejectedByPayer: "Rejected by the customer"
        case .cardDeclined: "Card declined"
        case .unspecified, .UNRECOGNIZED: nil
        }
    }

    /// Shown where the contract has no value.
    static let noValue = "—"

    /// The customer's name, or the dash the design draws: the backend leaves the name empty today.
    static func customer(_ payment: MerchantPayment) -> String {
        payment.customerDisplayName.isEmpty ? noValue : payment.customerDisplayName
    }

    /// An m08 row for VoiceOver: "12:41, Anna K., Paid, €12.50". The dash is never read.
    static func spoken(_ payment: MerchantPayment, calendar: Calendar = .current) -> String {
        let name = payment.customerDisplayName.isEmpty ? "customer unknown" : payment.customerDisplayName
        return [time(payment.createdDate, calendar: calendar), name, status(payment.status), amount(payment.amount)]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: dateLocale, calendar: calendar, timeZone: calendar.timeZone)
    }
}
