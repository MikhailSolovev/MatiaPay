import XCTest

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
        app.launchArguments += ["-uiTest", "YES", "-uiTestShakeButton", "YES", "-appMode", mode]
        if !scenarios.isEmpty {
            app.launchArguments += ["-uiTestScenario", scenarios.joined(separator: ",")]
        }
        app.launchEnvironment.merge(environment) { _, new in new }
        app.launch()
        return app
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
