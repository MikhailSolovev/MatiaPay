import SwiftUI

/// The bottom sheet of the design (c08): a panel 8 pt inside the screen's edges with 48 pt corners,
/// "glass thick" (white at 72 % over a blur), a grabber, 23 pt side insets, content from 36 pt under
/// the top edge to 31 pt above the bottom one.
///
/// Not the system sheet: iOS draws a partial-height sheet as clear glass, so the list behind reads
/// through it, and scales its content down to the inset panel, so every size comes out about 4 % small.
struct BottomSheetCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 48, style: .continuous)

        // Scrolls only when the largest text sizes make the content taller than the screen.
        ViewThatFits(in: .vertical) {
            VStack(spacing: 0) { content }
            ScrollView { VStack(spacing: 0) { content } }
        }
        .padding(.horizontal, 23)
        .padding(.top, 36)
        .padding(.bottom, 31)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .top) {
            Capsule()
                .fill(Color(hex: 0x3C3C43, opacity: 0.3))
                .frame(width: 38, height: 5)
                .padding(.top, 13)
                .accessibilityHidden(true)
        }
        .background {
            shape.fill(.ultraThinMaterial).shadow(color: Color(hex: 0x10222C, opacity: 0.10), radius: 14, x: 0, y: 8)
            shape.fill(Color.white.opacity(0.72))
            shape.strokeBorder(Color.white.opacity(0.7), lineWidth: 1)
        }
        .contentShape(shape)
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}

extension View {
    /// Shows `content` in a `BottomSheetCard` at the bottom of the screen, over a dim layer, while `item` is set.
    /// Apply it to the root of the screen so that the dim layer covers everything.
    /// A drag down, a tap on the dim layer and VoiceOver's escape gesture set `item` to nil, unless `canDismiss` is false.
    func bottomSheet<Item: Identifiable>(
        item: Binding<Item?>,
        canDismiss: Bool = true,
        @ViewBuilder content: @escaping (Item) -> some View
    ) -> some View {
        modifier(BottomSheet(item: item, canDismiss: canDismiss, sheet: content))
    }
}

private struct BottomSheet<Item: Identifiable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    let canDismiss: Bool
    @ViewBuilder let sheet: (Item) -> Sheet
    @GestureState private var pulledDown: CGFloat = 0

    func body(content: Content) -> some View {
        content.overlay {
            ZStack(alignment: .bottom) {
                if let item {
                    Color.scrim
                        .onTapGesture(perform: dismiss)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    BottomSheetCard { sheet(item) }
                        .offset(y: pulledDown)
                        .gesture(pull)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape, dismiss)
                        .transition(.move(edge: .bottom))
                }
            }
            // The dim layer covers the whole screen, and the panel sits 8 pt above its bottom edge, as drawn.
            .ignoresSafeArea()
            .animation(.snappy(duration: 0.3), value: item?.id)
            .animation(.snappy(duration: 0.2), value: pulledDown == 0)
        }
    }

    private var pull: some Gesture {
        DragGesture()
            .updating($pulledDown) { value, pulled, _ in pulled = max(0, value.translation.height) }
            .onEnded { if $0.translation.height > 120 { dismiss() } }
    }

    private func dismiss() {
        if canDismiss { item = nil }
    }
}
