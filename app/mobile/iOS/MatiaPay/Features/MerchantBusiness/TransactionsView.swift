import MatiaPayAPI
import SwiftUI

/// Entry point of the feature: the "Transactions" tab (m08), with the payment details (m09) pushed on it.
struct TransactionsView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model: TransactionsModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model { TransactionsList(model: model) }
            }
            .screenBackground()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MerchantPayment.self) { payment in
                TransactionDetailsView(payment: payment, api: app.dependencies.merchant) { model?.replace($0) }
            }
        }
        // On the stack, not on the list: it runs each time the tab is shown, so a payment just taken on
        // the Charge tab is in the list, and it does not run again when m09 is closed.
        .task {
            let model = model ?? TransactionsModel(api: app.dependencies.merchant)
            self.model = model
            await model.load()
        }
    }
}

/// m08: the "Today" total and the payments, grouped by day.
private struct TransactionsList: View {
    let model: TransactionsModel

    var body: some View {
        if case .failed(let error) = model.phase {
            LoadFailedView(error: error) { await model.load() }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Today")
                        .appText(.largeTitle, .ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("m08.title")
                        // The title stays where the design draws it, under the row of the top bar. The bar's
                        // one button is left out: what it does is written down nowhere.
                        .padding(.top, 46 + AppLayout.navGap)
                        .padding(.bottom, 16)
                    summary
                    payments
                }
                .padding(.horizontal, AppLayout.margin)
                .padding(.bottom, AppLayout.margin)
            }
            .refreshable { await model.load() }
            .safeAreaInset(edge: .bottom) {
                if model.refreshError != nil {
                    Text("Couldn't update the list. Pull down to try again.")
                        .appText(.footnote, .ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.surface, in: .capsule)
                        .padding(.horizontal, AppLayout.margin)
                        .padding(.bottom, 8)
                        .accessibilityIdentifier("m08.refreshError")
                }
            }
        }
    }

    private var summary: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Total").appText(.subhead, .inkSecondary)
                Text(model.phase == .loaded ? TransactionText.amount(model.today.amount) : TransactionText.noValue)
                    .appText(.amountTotal, .ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.phase == .loaded {
                Text(TransactionText.count(model.today.count)).appText(.body, .inkSecondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("m08.total")
    }

    @ViewBuilder
    private var payments: some View {
        if model.phase == .loading {
            Spinner()
                .frame(maxWidth: .infinity)
                .padding(.top, 48)
        } else if model.payments.isEmpty, model.nextPageToken.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No payments yet").appText(.headline, .ink)
                    Text("Payments you take show up here.").appText(.subhead, .inkSecondary)
                }
            }
            .padding(.top, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("m08.empty")
        } else {
            ForEach(model.days) { day in
                if let title = day.title {
                    SectionHeader(title).padding(.top, AppLayout.sectionGap)
                }
                ListCard {
                    ForEach(day.payments, id: \.id) { payment in
                        NavigationLink(value: payment) {
                            TransactionRow(payment: payment)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(TransactionText.spoken(payment))
                        .accessibilityIdentifier("m08.row.\(payment.id)")
                    }
                }
                // Today's card sits 14 pt under the total; a titled day brings its own gap.
                .padding(.top, day.title == nil ? 14 : 0)
            }
            if !model.nextPageToken.isEmpty {
                // Comes on screen at the end of the list; a new token means there is one more page to ask for.
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .task(id: model.nextPageToken) { await model.loadMore() }
            }
        }
    }
}

#if DEBUG
#Preview("m08") {
    TransactionsView().environment(AppEnvironment.demo())
}

#Preview("m08 empty") {
    TransactionsView().environment(AppEnvironment.demo("business.empty"))
}
#endif
