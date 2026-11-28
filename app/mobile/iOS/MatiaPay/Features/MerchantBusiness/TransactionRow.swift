import MatiaPayAPI
import SwiftUI

/// One payment of m08: time, customer, status chip, amount.
struct TransactionRow: View {
    let payment: MerchantPayment
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ListRow {
            if typeSize.isAccessibilitySize {
                // Four columns do not fit large text: time and status above, customer and amount below.
                VStack(alignment: .leading, spacing: 4) {
                    HStack { time; Spacer(); TransactionStatusChip(status: payment.status) }
                    HStack { customer; Spacer(); amount }
                }
            } else {
                time.frame(minWidth: 42, alignment: .leading)
                customer.frame(maxWidth: .infinity, alignment: .leading)
                TransactionStatusChip(status: payment.status)
                amount.frame(minWidth: 72, alignment: .trailing)
            }
        }
        // The whole row is the tap target, the gaps between the columns too.
        .contentShape(.rect)
    }

    private var time: some View {
        Text(TransactionText.time(payment.createdDate)).appText(.footnote, .inkSecondary)
    }

    private var customer: some View {
        // The customer is the only column that gives way; the chip and the amount never shrink.
        Text(TransactionText.customer(payment))
            .appText(.bodyEmphasis, payment.customerDisplayName.isEmpty ? .inkSecondary : .ink)
            .lineLimit(1)
    }

    private var amount: some View {
        Text(TransactionText.amount(payment.amount))
            .appText(.headline, payment.status == .declined ? .inkSecondary : .ink)
            .fixedSize()
    }
}

/// The status chip of a payment, as m08 and m09 draw it.
struct TransactionStatusChip: View {
    let status: PaymentStatus

    var body: some View {
        StatusChip(TransactionText.status(status), tone: tone).fixedSize()
    }

    private var tone: StatusChip.Tone {
        switch status {
        case .paid: .success
        case .declined: .error
        default: .neutral
        }
    }
}
