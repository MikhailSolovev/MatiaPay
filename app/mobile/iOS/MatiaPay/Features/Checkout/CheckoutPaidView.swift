import MatiaPayAPI
import SwiftUI

/// m05 Paid: full-screen green, for the customer and the merchant at once. Closes by itself after
/// 4 s, or on a tap.
struct CheckoutPaidView: View {
    let amount: Money
    /// "Anna K."; empty while the backend does not fill it.
    let customerName: String
    let done: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var barIsFull = false

    /// A variable only so that a UI-test scenario can keep the screen up.
    static var autoCloseSeconds = 4.0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image.checkmark
                .fontWeight(.bold)
                .iconBox(92)
                .foregroundStyle(.white)
                .frame(width: 172, height: 172)
                .appGlass(.clear, in: .circle)
                .accessibilityHidden(true)
            Text("Paid \(amount.formatted())")
                .appText(.amountPaid, .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .dynamicTypeSize(.large)
                .padding(.top, 38)
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: "Done", done)
                .accessibilityIdentifier("m05.title")
            Text(firstName.map { "Thank you, \($0)" } ?? "Thank you")
                .appText(.promptSecondary, .white.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 6)
                .accessibilityIdentifier("m05.thanks")
            Spacer()
            Spacer()
            Text("Receipt sent to your MatiaPay app")
                .appText(.subhead, .white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("m05.receipt")
            Capsule()
                .fill(.white.opacity(0.3))
                .frame(height: 4)
                .overlay {
                    Capsule().fill(.white).scaleEffect(x: barIsFull ? 1 : 0, anchor: .leading)
                }
                .clipShape(.capsule)
                .padding(.top, 16)
                .padding(.bottom, 30)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 40)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .screenBackground(.successScreen)
        .contentShape(.rect)
        .onTapGesture(perform: done)
        .task {
            // VoiceOver reads three sentences here: the screen then waits for a tap.
            guard !voiceOver else { return }
            withAnimation(.linear(duration: Self.autoCloseSeconds)) { barIsFull = true }
            try? await Task.sleep(for: .seconds(Self.autoCloseSeconds))
            if !Task.isCancelled { done() }
        }
    }

    /// "Anna K." is a first name and an initial: the initial is dropped.
    private var firstName: String? {
        var parts = customerName.split(separator: " ")
        if parts.count > 1, let last = parts.last, last.count == 2, last.hasSuffix(".") { parts.removeLast() }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
