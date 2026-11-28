#if DEBUG
import Foundation

/// JCC's screens for the simulator and tests: nothing is shown, the scripted outcome comes back.
@MainActor
final class DemoJCC: JCCScreens {
    var addCardOutcome = JCCOutcome.finished(bankMessage: nil)
    var threeDSOutcome = JCCOutcome.finished(bankMessage: nil)
    /// Whether the bank's check passes when the customer finishes it.
    var threeDSPasses = true
    private(set) var openedOrders: [String] = []
    private weak var backend: DemoBackend?

    init(backend: DemoBackend) {
        self.backend = backend
    }

    func addCard(orderID: String) async -> JCCOutcome {
        openedOrders.append(orderID)
        try? await Task.sleep(for: .milliseconds(300))
        if case .finished = addCardOutcome { backend?.finishCardForm() }
        return addCardOutcome
    }

    func passThreeDSecure(orderID: String) async -> JCCOutcome {
        openedOrders.append(orderID)
        try? await Task.sleep(for: .milliseconds(300))
        if case .finished = threeDSOutcome { backend?.finishThreeDS(orderID: orderID, passed: threeDSPasses) }
        return threeDSOutcome
    }
}

/// The in-memory stand-ins the app runs on in the simulator, in previews and in tests.
@MainActor
struct Demo {
    let backend: DemoBackend
    let capture: DemoCapture
    let jcc: DemoJCC

    /// A fresh customer (nothing enrolled) and a merchant with a few payments.
    init() {
        backend = DemoBackend()
        backend.payments = DemoBackend.samplePayments()
        capture = DemoCapture()
        jcc = DemoJCC(backend: backend)
    }

    /// The demo set for this process, or nil when the app must talk to the real backend.
    ///
    /// Launch arguments (each "-key value", read through UserDefaults):
    /// - `-uiTest YES`: use the demo set on a phone too. The simulator and unit tests always do.
    /// - `-uiTestScenario <name>`: a state a feature defines, see `apply(scenario:)`.
    /// - `-appMode customer|merchant` picks the mode, `-uiTestShakeButton YES` shows the shake button.
    static func forThisProcess() -> Demo? {
        let defaults = UserDefaults.standard
        // The simulator has no camera, so the real capture cannot run there: it always gets the demo set.
        #if !targetEnvironment(simulator)
        guard defaults.bool(forKey: "uiTest") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil else { return nil }
        #endif

        let demo = Demo()
        if defaults.bool(forKey: "uiTest") {
            // UI tests wait for every answer: keep the answers quick.
            demo.backend.delay = .milliseconds(50)
            demo.capture.script.stepDelay = .milliseconds(150)
        }
        for scenario in (defaults.string(forKey: "uiTestScenario") ?? "").split(separator: ",") {
            demo.apply(scenario: String(scenario))
        }
        return demo
    }

    /// Scenario names are "<feature>.<state>", e.g. "checkout.declined"; several can be joined with ",".
    /// Each feature owns its names in its own file and ignores the others.
    func apply(scenario: String) {
        switch scenario {
        case "enrolled":
            backend.account = DemoBackend.enrolledAccount
        case "backendDown":
            for call in [DemoBackend.Call.account, .merchantPayments, .customerPayments, .startPayment] {
                backend.failures[call] = .unavailable("connection refused")
            }
        default:
            EnrolmentScenarios.apply(scenario, to: self)
            CheckoutScenarios.apply(scenario, to: self)
            CustomerHomeScenarios.apply(scenario, to: self)
            MerchantBusinessScenarios.apply(scenario, to: self)
        }
    }
}

extension AppEnvironment {
    /// For SwiftUI previews and unit tests: `.environment(AppEnvironment.demo())`.
    static func demo(_ scenarios: String...) -> AppEnvironment {
        let demo = Demo()
        scenarios.forEach { demo.apply(scenario: $0) }
        return AppEnvironment(demo: demo)
    }
}
#endif
