import SwiftUI

/// The two modes of the one app (product decision 0010).
enum AppMode: String, CaseIterable, Sendable {
    /// "Pay with my face": the c screens.
    case customer
    /// "Take payments": the m screens.
    case merchant
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var app
    // The first launch opens customer mode; later launches open the mode used last.
    @AppStorage("appMode") private var mode = AppMode.customer
    @State private var showsModeChooser = false

    var body: some View {
        Group {
            switch mode {
            case .customer: CustomerRootView()
            case .merchant: MerchantRootView()
            }
        }
        .onShake {
            if !app.isModeSwitchLocked { showsModeChooser = true }
        }
        .modeChooser(isPresented: $showsModeChooser, mode: $mode)
        // The designs are light only.
        .preferredColorScheme(.light)
        .tint(Color.accentText)
        #if DEBUG
        // Top centre: the corners belong to the back, close and menu buttons.
        .overlay(alignment: .top) { ShakeTestButton() }
        #endif
    }
}

struct CustomerRootView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var session: CustomerSession?

    var body: some View {
        Group {
            switch session?.stage {
            case nil, .loading:
                ProgressView()
                    .accessibilityIdentifier("customer.loading")
            case .failed(let error):
                LoadFailedView(error: error) { await session?.load() }
            case .enrolment:
                if let session { EnrolmentFlowView(session: session) }
            case .home:
                if let session { CustomerHomeView(session: session) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
        .task {
            guard session == nil else { return }
            let session = CustomerSession(api: app.dependencies.customer)
            self.session = session
            await session.load()
        }
    }
}

struct MerchantRootView: View {
    private enum Tab: Hashable { case charge, transactions }
    @State private var tab = Tab.charge

    var body: some View {
        // iOS 26 draws the tab bar as the floating glass capsule of the designs.
        TabView(selection: $tab) {
            SwiftUI.Tab(value: Tab.charge) {
                CheckoutView()
            } label: {
                Label { Text("Charge") } icon: { Image.faceScan }
            }
            SwiftUI.Tab(value: Tab.transactions) {
                TransactionsView()
            } label: {
                Label { Text("Transactions") } icon: { Image.list }
            }
        }
    }
}
