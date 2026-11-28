import SwiftUI

@main
struct MatiaPayApp: App {
    @State private var app = AppEnvironment.forThisProcess()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .task { await app.run() }
        }
    }
}
