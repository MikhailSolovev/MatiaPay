import MatiaPayAPI
import SwiftUI

/// m09: one payment and its full refund. Pushed from an m08 row.
struct TransactionDetailsView: View {
    @State private var model: TransactionDetailsModel
    @State private var confirmsRefund = false

    init(payment: MerchantPayment, api: any MerchantAPI, onChange: @escaping (MerchantPayment) -> Void) {
        _model = State(initialValue: TransactionDetailsModel(payment: payment, api: api, onChange: onChange))
    }

    var body: some View {
        let payment = model.payment
        ScrollView {
            VStack(spacing: 0) {
                Text(TransactionText.amount(payment.amount))
                    .appText(.amountDetail, .ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityIdentifier("m09.amount")
                TransactionStatusChip(status: payment.status)
                    .padding(.top, 6)
                    .accessibilityIdentifier("m09.status")
                ListCard {
                    row("Date", TransactionText.dayAndTime(payment.createdDate), id: "m09.date")
                    row("Customer", TransactionText.customer(payment), id: "m09.customer")
                        .accessibilityLabel("Customer, \(payment.customerDisplayName.isEmpty ? "unknown" : payment.customerDisplayName)")
                    // The id is made to be read aloud, character by character.
                    row("Payment ID", payment.id, id: "m09.paymentID").speechSpellsOutCharacters()
                    if payment.status == .declined, let reason = TransactionText.reason(payment.declineReason) {
                        row("Reason", reason, id: "m09.reason")
                    }
                }
                .padding(.top, 24)
                if model.showsVerification {
                    SectionHeader("Verification").padding(.top, AppLayout.sectionGap)
                    ListCard(hasTiles: true) {
                        check("Gesture", .gestureVictory, id: "m09.verification.gesture")
                        check("Live person", .shieldCheck, id: "m09.verification.livePerson")
                        check("Face match", .faceScan, id: "m09.verification.faceMatch")
                    }
                }
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.top, AppLayout.navGap)
            .padding(.bottom, AppLayout.margin)
        }
        .screenBackground()
        .navigationTitle("Payment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Payment")
                    .appText(.headline, .ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("m09.title")
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .bottomBar {
            if model.canRefund { refundButton }
        }
        .task { await model.refresh() }
        .onChange(of: payment.status) { _, status in
            if status == .refunded { AccessibilityNotification.Announcement("Refunded").post() }
        }
        .alert(
            "Refund didn't go through",
            isPresented: Binding { model.refundFailure != nil } set: { if !$0 { model.refundFailure = nil } },
            presenting: model.refundFailure
        ) { _ in
            // The merchant confirmed this refund already, and a payment is never refunded twice.
            Button("Try again") { Task { await model.refund() } }
                .accessibilityIdentifier("m09.refundFailed.retry")
            Button("Cancel", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private var refundButton: some View {
        Button {
            confirmsRefund = true
        } label: {
            if model.isRefunding {
                ProgressView().tint(Color.error)
            } else {
                Label { Text("Refund") } icon: { Image.refund }
            }
        }
        .buttonStyle(.secondary(.destructive))
        .disabled(model.isRefunding)
        .accessibilityLabel(model.isRefunding ? "Refunding" : "Refund")
        .accessibilityIdentifier("m09.refund")
        // The safeguard of a refund: it names the amount, and only its destructive button sends the money back.
        .alert("Refund \(TransactionText.amount(model.payment.amount))?", isPresented: $confirmsRefund) {
            Button("Refund", role: .destructive) { Task { await model.refund() } }
                .accessibilityIdentifier("m09.refund.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The whole amount goes back to the customer's card. This can't be undone.")
        }
    }

    /// A label and its value; one VoiceOver element.
    private func row(_ label: String, _ value: String, id: String) -> some View {
        ListRow {
            Text(label).appText(.body, .ink).fixedSize()
            Text(value)
                .appText(.body, .inkSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    /// One of the three checks a paid payment passed.
    private func check(_ title: String, _ icon: Image, id: String) -> some View {
        IconTileRow(IconTile(icon, tone: .success), title: title, titleStyle: .body) {
            Image.checkmark.fontWeight(.semibold).iconBox(24).foregroundStyle(Color.ink)
        }
        .accessibilityLabel("\(title), passed")
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
#Preview("m09 paid") {
    NavigationStack {
        TransactionDetailsView(payment: DemoBackend.samplePayments()[0].merchantView, api: Demo().backend) { _ in }
    }
}

#Preview("m09 declined") {
    NavigationStack {
        TransactionDetailsView(payment: DemoBackend.samplePayments()[2].merchantView, api: Demo().backend) { _ in }
    }
}
#endif
