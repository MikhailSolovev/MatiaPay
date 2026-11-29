import XCTest

/// s01 Choose mode.
final class ModeChooserUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testShakeOpensTheChooserWithTheCurrentModeTicked() throws {
        let app = launchApp(mode: "merchant")

        shakeDevice()

        XCTAssertTrue(app.staticTexts["s01.title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["s01.option.merchant"].isSelected)
        XCTAssertFalse(app.buttons["s01.option.customer"].isSelected)
        attachScreenshot(of: app, named: "s01-choose-mode")
    }

    @MainActor
    func testChoosingAModeSwitchesTheApp() throws {
        let app = launchApp(mode: "merchant")
        XCTAssertTrue(app.tabBars.buttons["Transactions"].waitForExistence(timeout: 5))

        shakeDevice()
        app.buttons["s01.option.customer"].tap()

        // Customer mode with a fresh account starts at c01.
        XCTAssertTrue(app.staticTexts["c01.title"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["s01.title"].exists)
        XCTAssertFalse(app.tabBars.buttons["Transactions"].exists)
    }

    @MainActor
    func testCancelKeepsTheMode() throws {
        let app = launchApp(mode: "merchant")

        shakeDevice()
        app.buttons["s01.cancel"].tap()

        XCTAssertTrue(app.staticTexts["s01.title"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Transactions"].exists)
    }

    @MainActor
    func testShakeOpensTheChooserInCustomerModeToo() throws {
        let app = launchApp(mode: "customer")
        XCTAssertTrue(app.staticTexts["c01.title"].waitForExistence(timeout: 5))

        shakeDevice()

        XCTAssertTrue(app.staticTexts["s01.title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["s01.option.customer"].isSelected)
    }
}
