import MatiaPayAPI
import SwiftUI

/// The app-wide object in the SwiftUI environment: `@Environment(AppEnvironment.self) private var app`.
@MainActor
@Observable
final class AppEnvironment {
    let dependencies: Dependencies
    /// Kept to run the connection; nil with the demo backend.
    private let backend: Backend?
    #if DEBUG
    /// The in-memory backend, camera and JCC screens, when the app runs on them.
    let demo: Demo?
    #endif

    /// Screens that must not be left by a shake (a payment or a capture in progress) hold a lock.
    private(set) var modeSwitchLocks = 0
    var isModeSwitchLocked: Bool { modeSwitchLocks > 0 }

    init(live config: AppConfig) {
        do {
            let backend = try Backend(BackendConfig(
                host: config.apiHost,
                port: config.apiPort,
                tls: config.apiTLS,
                merchantToken: config.merchantToken,
                customerToken: config.customerToken
            ))
            self.backend = backend
            var jcc: any JCCScreens = JCCGateway(gateway: config.jccGateway, returnHost: "matiapay.invalid")
            #if DEBUG
            if config.jccStandIn {
                jcc = JCCStandIn(gateway: config.jccGateway, returnHost: "matiapay.invalid")
            }
            #endif
            dependencies = Dependencies(merchant: backend, customer: backend, capture: .live, jcc: jcc)
        } catch {
            // Only a host or port that cannot be a network address gets here: a build setting to fix.
            fatalError("Backend configuration: \(error)")
        }
        #if DEBUG
        demo = nil
        #endif
    }

    #if DEBUG
    init(demo: Demo) {
        backend = nil
        self.demo = demo
        dependencies = Dependencies(merchant: demo.backend, customer: demo.backend, capture: demo.capture.service, jcc: demo.jcc)
    }
    #endif

    /// What this process runs on. The simulator has no camera and usually no backend, so Debug builds
    /// there, and every test, use the demo backend and the scripted camera.
    static func forThisProcess() -> AppEnvironment {
        #if DEBUG
        if let demo = Demo.forThisProcess() {
            return AppEnvironment(demo: demo)
        }
        #endif
        return AppEnvironment(live: .current)
    }

    /// Keeps the connection to the backend open. Runs as long as the app does.
    func run() async {
        try? await backend?.run()
    }

    func lockModeSwitch() { modeSwitchLocks += 1 }
    func unlockModeSwitch() { modeSwitchLocks = max(0, modeSwitchLocks - 1) }
}

extension View {
    /// While this view is on screen a shake does not open the mode chooser.
    func locksModeSwitch() -> some View {
        modifier(ModeSwitchLock())
    }
}

private struct ModeSwitchLock: ViewModifier {
    @Environment(AppEnvironment.self) private var app

    func body(content: Content) -> some View {
        content
            .onAppear { app.lockModeSwitch() }
            .onDisappear { app.unlockModeSwitch() }
    }
}
