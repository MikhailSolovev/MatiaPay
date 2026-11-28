import SwiftUI

/// c06 Link card: "Add card" opens JCC's own card form; afterwards the account is asked until the
/// card shows up. Also where "Remove card" on c10 leads.
struct LinkCardView: View {
    let model: EnrolmentModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Add a card for face payments")
                    .appText(.largeTitle, .ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("c06.title")
                cardPicture
                    .frame(maxWidth: .infinity)
                ListCard(hasTiles: true) {
                    IconTileRow(
                        IconTile(.lock), title: "We never see your card number",
                        subtitle: "It's stored by JCC, our licensed payment partner.", subtitleStyle: .subhead
                    )
                    .accessibilityIdentifier("c06.point.cardNumber")
                    IconTileRow(
                        IconTile(.shieldCheck), title: "Your bank may ask you to confirm",
                        subtitle: "One quick check in your banking app.", subtitleStyle: .subhead
                    )
                    .accessibilityIdentifier("c06.point.bank")
                }
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.top, AppLayout.navGap)
            .padding(.bottom, AppLayout.margin)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            EnrolmentBackBar(identifier: "c06.back") { model.close() }
        }
        .screenBackground()
        .bottomBar {
            Button("Add card") { Task { await model.addCard() } }
                .buttonStyle(.primary(isLoading: model.isBusy))
                .accessibilityIdentifier("c06.addCard")
            HStack(spacing: 8) {
                if model.isWaitingForCard { Spinner(size: 18, lineWidth: 2.5) }
                Text(model.isWaitingForCard ? "Checking your card…" : "Visa · Mastercard")
                    .appText(.footnote, .inkSecondary)
                    .accessibilityLabel(model.isWaitingForCard ? "Checking your card" : "Visa and Mastercard")
                    .accessibilityIdentifier("c06.footer")
            }
            .frame(minHeight: 18)
        }
        .onChange(of: model.isWaitingForCard) { _, isWaiting in
            if isWaiting { enrolmentAnnounce("Checking your card") }
        }
    }

    /// An illustration, not the customer's card: its texts never change and do not scale.
    private var cardPicture: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Matia").foregroundStyle(Color.white)
                Text("Pay").foregroundStyle(Color.accent)
            }
            .font(.custom(AppFont.bold.rawValue, fixedSize: 17))
            .tracking(0.3)
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(hex: 0xD9B762))
                .frame(width: 44, height: 34)
                .padding(.top, 22)
            Spacer(minLength: 0)
            Text("•••• •••• •••• ••••")
                .font(.custom(AppFont.regular.rawValue, fixedSize: 19))
                .tracking(3)
                .foregroundStyle(Color.white)
            Text("YOUR BANK CARD")
                .font(.custom(AppFont.regular.rawValue, fixedSize: 12))
                .tracking(1.5)
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.top, 8)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(width: 320, height: 200, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.illustrationDark)
                .shadow(color: Color(hex: 0x10222C, opacity: 0.28), radius: 21, x: 0, y: 18)
        }
        .accessibilityHidden(true)
    }
}
