import SwiftUI

/// A tab of `FloatingTabBar`: a small enum whose cases are the tabs, in order.
protocol FloatingTabItem: Hashable, CaseIterable {
    var title: String { get }
    var icon: Image { get }
}

/// The floating glass capsule with the merchant tabs. Put it in `.safeAreaInset(edge: .bottom)`.
/// Each tab gets the accessibility identifier "tabBar.<case name>".
struct FloatingTabBar<Tab: FloatingTabItem>: View {
    @Binding var selection: Tab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(Tab.allCases), id: \.self) { tab in
                let isSelected = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 2) {
                        tab.icon.iconBox(24)
                            .foregroundStyle(isSelected ? Color.accent : Color.tabInactive)
                        Text(tab.title)
                            .appText(.tabLabel, isSelected ? .accentText : .tabInactive)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.white.opacity(0.75).shadow(.inner(color: .white, radius: 0.6, x: 0, y: 1)))
                                .shadow(color: Color(hex: 0x10222C, opacity: 0.08), radius: 4.7, x: 0, y: 2)
                        }
                    }
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tabBar.\(tab)")
            }
        }
        .padding(5)
        .appGlass(.regular, in: .capsule)
        .padding(.horizontal, AppLayout.tabBarInset)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}
