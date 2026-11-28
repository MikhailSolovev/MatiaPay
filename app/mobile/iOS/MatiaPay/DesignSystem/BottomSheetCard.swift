import SwiftUI

/// Content of the confirmation sheet (c08): 23 pt side insets, first row 36 pt under the top edge.
struct BottomSheetCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 23)
            .padding(.top, 36)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    /// Presents `content` as the system sheet at a fixed height with the grabber.
    /// On iOS 26 a partial-height sheet is an inset glass panel with large corners, which is what the design draws.
    func bottomSheet(
        isPresented: Binding<Bool>,
        height: CGFloat = 436,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        sheet(isPresented: isPresented) {
            BottomSheetCard(content: content)
                .presentationDetents([.height(height)])
                .presentationDragIndicator(.visible)
        }
    }
}
