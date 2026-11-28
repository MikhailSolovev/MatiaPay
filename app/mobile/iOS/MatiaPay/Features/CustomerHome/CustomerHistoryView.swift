import MatiaPayAPI
import SwiftUI

/// c10 "Payments": the customer's face payments by day, and the "..." menu with the two account actions.
struct CustomerHistoryView: View {
    let model: CustomerHomeModel
    @State private var showsMenu = false
    /// The action whose confirmation dialog is up.
    @State private var asking: CustomerHomeModel.AccountAction?

    var body: some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) { topBar }
            .screenBackground()
            .menuCard(isPresented: $showsMenu) {
                MenuCardItem("Remove card", icon: .creditCard) { asking = .removeCard }
                    .accessibilityIdentifier("c10.menu.removeCard")
                MenuCardItem("Delete my face data", icon: .trash, role: .destructive) { asking = .deleteFaceData }
                    .accessibilityIdentifier("c10.menu.deleteFaceData")
            }
            // Both actions are final for the customer and reach JCC or delete biometric data: never without this dialog.
            .confirmationDialog(
                asking?.texts.question ?? "",
                isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                titleVisibility: .visible,
                presenting: asking
            ) { action in
                Button(action.texts.title, role: .destructive) { Task { await model.perform(action) } }
                    .accessibilityIdentifier("c10.\(action.texts.id).confirm")
                Button("Cancel", role: .cancel) {}
            } message: { action in
                Text(action.texts.consequences)
            }
            .alert(
                model.failedAction?.texts.failureTitle ?? "",
                isPresented: Binding(get: { model.failedAction != nil }, set: { if !$0 { model.failedAction = nil } }),
                presenting: model.failedAction
            ) { action in
                Button("Try again") { Task { await model.perform(action) } }
                    .accessibilityIdentifier("c10.actionFailed.retry")
                Button("Cancel", role: .cancel) {}
            } message: { action in
                Text(action.texts.failureAdvice)
            }
    }

    /// Stays usable while the list loads or failed: deleting face data must not wait for the list.
    private var topBar: some View {
        HStack {
            Spacer()
            Button("More", systemImage: "ellipsis") { showsMenu.toggle() }
                .buttonStyle(.glassCircle)
                .disabled(model.runningAction != nil)
                .accessibilityIdentifier("c10.menu")
        }
        .padding(.horizontal, AppLayout.navInset)
    }

    private var title: some View {
        Text("Payments")
            .appText(.largeTitle, .ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("c10.title")
            .padding(.top, 7)
    }

    @ViewBuilder private var content: some View {
        if case .failed(let error) = model.phase {
            VStack(spacing: 0) {
                title.padding(.horizontal, AppLayout.margin)
                LoadFailedView(error: error) { await model.reload() }
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    title
                    if model.refreshError != nil {
                        Text("Couldn't load your payments. Check your connection.")
                            .appText(.footnote, .errorText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("c10.refreshError")
                            .padding(.top, 8)
                    }
                    if model.phase == .loading {
                        ProgressView()
                            .tint(Color.accent)
                            .accessibilityIdentifier("c10.loading")
                            .padding(.top, 80)
                    } else {
                        list
                    }
                }
                .padding(.horizontal, AppLayout.margin)
                .padding(.bottom, AppLayout.margin)
            }
            .refreshable { await model.reload() }
        }
    }

    @ViewBuilder private var list: some View {
        let sections = CustomerHomeFormat.sections(of: model.payments)
        if sections.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No payments yet").appText(.headline, .ink)
                    Text("Pay with your face at a shop that takes MatiaPay. Your payments show up here.")
                        .appText(.subhead, .inkSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("c10.empty")
            .padding(.top, AppLayout.sectionGap)
        }
        ForEach(sections) { section in
            if let day = section.day {
                SectionHeader(CustomerHomeFormat.dayTitle(day))
                    .padding(.top, AppLayout.sectionGap)
            }
            ListCard(hasTiles: true) {
                ForEach(section.payments, id: \.id) { row($0) }
            }
            .padding(.top, section.day == nil ? AppLayout.sectionGap : 0)
        }
        if model.hasMore {
            ProgressView()
                .tint(Color.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, AppLayout.margin)
                // Runs when the end of the list comes on screen, and again after each page that was added.
                .task(id: model.payments.count) { await model.loadMore() }
        }
    }

    private func row(_ payment: CustomerPayment) -> some View {
        // The backend does not fill the merchant's name yet.
        let name = payment.merchantName.isEmpty ? "Payment" : payment.merchantName
        let chip = payment.status.historyChip
        let amount = Text(payment.amount.formatted())
            .appText(.headline, payment.status == .declined ? .inkSecondary : .ink)
            .fixedSize()
        return IconTileRow(
            IconTile(.storefront),
            title: name,
            // Every payment in this app is a face payment.
            subtitle: payment.createdDate.map { "\(CustomerHomeFormat.time($0)) · face" } ?? "face"
        ) {
            VStack(alignment: .trailing, spacing: 0) {
                amount
                if let chip { StatusChip(chip.title, tone: chip.tone) }
            }
            .layoutPriority(1)
        }
        .lineLimit(1)
        .contentShape(.rect)
        // Only a row that waits for the customer does something: it opens c08 again.
        .onTapGesture { model.open(payment) }
        .accessibilityAddTraits(payment.needsAnswer ? .isButton : [])
        .accessibilityLabel([name, CustomerHomeFormat.spokenAmount(payment.amount), payment.createdDate.map { CustomerHomeFormat.dayAndTime($0) }].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(chip?.title ?? "")
        .accessibilityIdentifier("c10.row.\(payment.id)")
    }
}

/// The wording of one account action: its menu and dialog button, the dialog, and the failure alert.
private struct AccountActionTexts {
    let id, title, question, consequences, failureTitle, failureAdvice: String
}

extension CustomerHomeModel.AccountAction {
    fileprivate var texts: AccountActionTexts {
        switch self {
        case .removeCard:
            AccountActionTexts(
                id: "removeCard",
                title: "Remove card",
                question: "Remove your card?",
                consequences: "You can't pay with your face until you add a card again. Your payments stay in this list.",
                failureTitle: "Couldn't remove your card",
                failureAdvice: "Try again."
            )
        case .deleteFaceData:
            AccountActionTexts(
                id: "deleteFaceData",
                title: "Delete my face data",
                question: "Delete your face data?",
                consequences: "We delete your face template and the face from your ID photo. Face pay stops. To use it again you scan your ID and take a selfie again.",
                failureTitle: "Couldn't delete your face data",
                failureAdvice: "Nothing was deleted. Try again."
            )
        }
    }
}
