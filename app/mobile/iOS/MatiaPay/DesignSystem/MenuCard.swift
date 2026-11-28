import SwiftUI

/// The small white menu that opens under the "more" button (c10): 262 pt wide, 26 pt radius, rows with dividers.
struct MenuCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { items in
                ForEach(items) { item in
                    if item.id != items.first?.id {
                        Color.divider.frame(height: 1).padding(.horizontal, 12)
                    }
                    item
                }
            }
        }
        .padding(7)
        .frame(width: 262)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.surface)
                .shadow(color: Color(hex: 0x10222C, opacity: 0.10), radius: 14, x: 0, y: 8)
        }
    }
}

/// One action of a `MenuCard`: 24 pt icon and a body label; `.destructive` draws both in the error colour.
struct MenuCardItem: View {
    private let title: String
    private let icon: Image
    private let role: ButtonRole?
    private let action: () -> Void

    init(_ title: String, icon: Image, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            HStack(spacing: 14) {
                icon.iconBox(24)
                Text(title).appText(.body)
            }
            .foregroundStyle(role == .destructive ? Color.error : Color.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Shows a `MenuCard` at the top trailing corner, 6 pt under a 46 pt navigation button, and closes it on a tap
    /// outside or on one of its items. Apply it to the root of the screen.
    func menuCard(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        overlay {
            if isPresented.wrappedValue {
                MenuCard(content: content)
                    .simultaneousGesture(TapGesture().onEnded { isPresented.wrappedValue = false })
                    .accessibilityAddTraits(.isModal)
                    .accessibilityAction(.escape) { isPresented.wrappedValue = false }
                    .padding(.trailing, AppLayout.navInset)
                    .padding(.top, 46 + 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .background {
                        Color.clear
                            .contentShape(.rect)
                            .ignoresSafeArea()
                            .onTapGesture { isPresented.wrappedValue = false }
                            .accessibilityHidden(true)
                    }
            }
        }
    }
}
