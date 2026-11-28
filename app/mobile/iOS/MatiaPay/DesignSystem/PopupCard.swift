import SwiftUI

/// The white card of a popup (m02, s01): 36 pt radius, 20 pt padding, content centred with a 17 pt gap.
/// Near-opaque by the brand rules, so it is a solid surface and not glass.
struct PopupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 17) { content }
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .fill(Color.surface)
                    .shadow(color: Color(hex: 0x10222C, opacity: 0.10), radius: 14, x: 0, y: 8)
            }
    }
}

extension View {
    /// Shows `content` in a `PopupCard` in the middle of the screen over a dim layer that blocks what is behind.
    /// Apply it to the root of the screen (outside the tab bar) so that the dim layer covers everything.
    /// Only the popup's own buttons close it; VoiceOver's escape gesture sets `isPresented` to false.
    func popup(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        overlay {
            ZStack {
                if isPresented.wrappedValue {
                    Color.scrim
                        .ignoresSafeArea()
                        .transition(.opacity)
                    PopupCard(content: content)
                        .padding(.horizontal, AppLayout.margin)
                        .accessibilityAddTraits(.isModal)
                        .accessibilityAction(.escape) { isPresented.wrappedValue = false }
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: isPresented.wrappedValue)
        }
    }
}
