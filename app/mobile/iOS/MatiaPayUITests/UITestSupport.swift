import XCTest
import notify

extension XCTestCase {
    /// Launches the app on its demo backend and scripted camera.
    /// - Parameters:
    ///   - mode: "customer" or "merchant".
    ///   - scenarios: demo states, e.g. "enrolled", "checkout.declined" (see each feature's Scenarios file).
    @MainActor
    func launchApp(mode: String = "customer", scenarios: [String] = [], environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        // "-key value" pairs land in UserDefaults and win over stored values. Always pass a
        // value: a bare "-flag" is not visible through UserDefaults.
        app.launchArguments += ["-uiTest", "YES", "-appMode", mode]
        // The same language and region on every machine, whatever the simulator is set to.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_IE"]
        if !scenarios.isEmpty {
            app.launchArguments += ["-uiTestScenario", scenarios.joined(separator: ",")]
        }
        app.launchEnvironment.merge(environment) { _, new in new }
        app.launch()
        return app
    }

    /// Shakes the simulator: what its Device > Shake menu item does.
    func shakeDevice() {
        notify_post("com.apple.UIKit.SimulatorShake")
    }

    /// Kept in the .xcresult even when the test passes; export with xcresulttool.
    @MainActor
    func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
