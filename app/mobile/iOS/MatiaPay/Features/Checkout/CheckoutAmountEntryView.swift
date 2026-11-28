import MatiaPayAPI
import SwiftUI

/// m01 Amount entry. The tab bar under it is the system's.
///
/// Not drawn, because the contract has no data for them: the shop-name pill and the "Note" pill.
struct CheckoutAmountEntryView: View {
    let amount: CheckoutAmount
    /// nil until the first sum is ready.
    let todayMinor: Int64?
    let isStarting: Bool
    let startError: APIError?
    let press: (CheckoutAmount.Key) -> Void
    let charge: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            GlassPill {
                Text("Today").appText(.pillValue, .inkSecondary)
                Text(todayMinor.map { Money(minor: $0).formatted() } ?? "—").appText(.pillValue, .ink)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("m01.today")
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, AppLayout.navInset)
            .padding(.top, 4)

            Spacer(minLength: 8)

            Text(amount.display)
                .appText(.amountKeypad, .ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The amount already fills the width: it does not grow with Dynamic Type.
                .dynamicTypeSize(.large)
                .padding(.horizontal, AppLayout.margin)
                .accessibilityLabel("Amount, \(amount.display)")
                .accessibilityIdentifier("m01.amount")

            Text(startError.map { "Couldn't start the payment. \($0.advice)" } ?? " ")
                .appText(.subhead, .errorText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AppLayout.margin)
                .opacity(startError == nil ? 0 : 1)
                .accessibilityHidden(startError == nil)
                .accessibilityIdentifier("m01.error")

            Spacer(minLength: 8)

            keypad

            Button(action: charge) {
                Label {
                    Text(amount.minor > 0 ? "Charge \(Money(minor: amount.minor).formatted())" : "Charge")
                } icon: {
                    Image.faceScan
                }
            }
            .buttonStyle(.primary(isLoading: isStarting))
            .disabled(amount.minor == 0)
            .accessibilityHint(amount.minor == 0 ? "Enter an amount first" : "")
            .accessibilityIdentifier("m01.charge")
            .padding(.horizontal, AppLayout.margin)
            .padding(.top, 18)
            .padding(.bottom, AppLayout.tabBarGap)
        }
        .screenBackground()
    }

    private var keypad: some View {
        GlassEffectContainer(spacing: 12) {
            Grid(horizontalSpacing: 22, verticalSpacing: 12) {
                ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                    GridRow {
                        ForEach(row, id: \.self) { digit in digitKey(digit) }
                    }
                }
                GridRow {
                    Button(".") { press(.point) }
                        .buttonStyle(.keypadKeyPlain)
                        .accessibilityLabel("Decimal point")
                        .accessibilityIdentifier("m01.key.point")
                    digitKey(0)
                    // A long press clears the amount; the button's own action is the short tap.
                    Button("Delete", systemImage: "delete.left") { press(.backspace) }
                        .buttonStyle(.keypadKeyPlain)
                        .simultaneousGesture(LongPressGesture().onEnded { _ in press(.clear) })
                        .accessibilityHint("Long press to clear")
                        .accessibilityAction(named: "Clear") { press(.clear) }
                        .accessibilityIdentifier("m01.key.delete")
                }
            }
        }
        .disabled(isStarting)
    }

    private func digitKey(_ digit: Int) -> some View {
        Button("\(digit)") { press(.digit(digit)) }
            .buttonStyle(.keypadKey)
            .accessibilityIdentifier("m01.key.\(digit)")
    }
}
