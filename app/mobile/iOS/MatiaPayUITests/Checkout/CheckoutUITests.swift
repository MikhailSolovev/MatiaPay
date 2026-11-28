import XCTest

/// The till (m01-m07) through the real UI, on the demo backend and the scripted camera.
/// Scenario names: MatiaPay/Features/Checkout/CheckoutScenarios.swift.
@MainActor
final class CheckoutUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: m01 Amount entry

    func testM01AmountEntry() {
        let app = launchTill()
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
        XCTAssertTrue(app.element("m01.today").exists)
        XCTAssertFalse(app.buttons["m01.charge"].isEnabled)
        attachScreenshot(of: app, named: "m01-empty")

        app.type("12.50")
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
        XCTAssertTrue(app.buttons["m01.charge"].isEnabled)
        XCTAssertTrue(app.buttons["m01.charge"].label.contains("12.50"))
        attachScreenshot(of: app, named: "m01-amount")

        // A third decimal and a second point are refused; backspace takes the last key back.
        app.type("9.")
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
        app.buttons["m01.key.delete"].tap()
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.5")
        app.buttons["m01.key.delete"].press(forDuration: 1)
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
        XCTAssertFalse(app.buttons["m01.charge"].isEnabled)
    }

    func testM01StartPaymentFails() {
        let app = launchTill(["checkout.startFails"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m01.error").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
        attachScreenshot(of: app, named: "m01-startFailed")
    }

    func testM01CameraDenied() {
        let app = launchTill(["checkout.cameraDenied"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m01.cameraDenied.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["m01.cameraDenied.settings"].exists)
        attachScreenshot(of: app, named: "m01-cameraDenied")

        app.buttons["m01.cameraDenied.cancel"].tap()
        XCTAssertTrue(app.element("m01.cameraDenied.title").waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
    }

    // MARK: m02 Turn to customer

    func testM02CancelReturnsToTheAmount() {
        let app = launchTill(["checkout.slowTurn"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m02.title").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m02.title").label, "Turn the phone to your customer")
        XCTAssertTrue(app.element("m02.text").exists)
        attachScreenshot(of: app, named: "m02-turnToCustomer")

        app.buttons["m02.cancel"].tap()
        XCTAssertTrue(app.element("m02.title").waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
    }

    func testM02ClosesWhenTheCameraSeesAFace() {
        let app = launchTill(["checkout.slowTurn"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m02.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m03.prompt").waitForExistence(timeout: 15))
        XCTAssertTrue(app.element("m02.title").waitForNonExistence(timeout: 5))
    }

    // MARK: m03 Show gesture

    func testM03ShowsTheSignAndRunsOutOfTime() {
        let app = launchTill(["checkout.slowCapture"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m03.prompt").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m03.prompt").label, "Show this sign next to your face")
        XCTAssertTrue(app.element("m03.amount").label.contains("12.50"))
        XCTAssertEqual(app.element("m03.gesture").label, "Show a peace sign, two fingers up")
        XCTAssertTrue(app.element("m03.seconds").exists)
        XCTAssertTrue(app.element("m03.hint").exists)
        attachScreenshot(of: app, named: "m03-showGesture")

        // Nobody shows the sign: the countdown ends on m07.
        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 30))
        XCTAssertEqual(app.element("m07.title").label, "Time ran out")
        XCTAssertTrue(app.buttons["m07.tryAgain"].exists)
        attachScreenshot(of: app, named: "m07-timeRanOut")
    }

    func testM03WrongSignThreeTimesIsNotRecognised() {
        let app = launchTill(["checkout.wrongGesture"])

        app.charge("12.50")

        // The prompt asks again, twice; the third wrong sign ends the payment.
        XCTAssertTrue(app.element("m03.prompt").waitForExistence(timeout: 10))
        let asksAgain = expectation(
            for: NSPredicate(format: "label == %@", "That's a different sign. Show this one"),
            evaluatedWith: app.element("m03.prompt")
        )
        wait(for: [asksAgain], timeout: 10)
        attachScreenshot(of: app, named: "m03-wrongGesture")

        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 15))
        XCTAssertEqual(app.element("m07.title").label, "We couldn't confirm it's you")

        app.buttons["m07.payAnotherWay"].tap()
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
    }

    // MARK: m04 Checking

    func testM04Checking() {
        let app = launchTill(["checkout.slowBackend"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m04.status").waitForExistence(timeout: 20))
        XCTAssertTrue(app.element("m04.status").label.hasPrefix("Checking. Gesture, done."))
        attachScreenshot(of: app, named: "m04-checking")

        XCTAssertTrue(app.element("m05.title").waitForExistence(timeout: 20))
    }

    func testM04LostAnswerIsResultUnknown() {
        let app = launchTill(["checkout.submitFails"])

        app.charge("12.50")

        XCTAssertTrue(app.element("unknown.title").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("unknown.title").label, "We couldn't check the payment")
        XCTAssertTrue(app.buttons["unknown.checkAgain"].exists)
        attachScreenshot(of: app, named: "m04-resultUnknown")

        // The backend still does not answer: the screen comes back.
        app.buttons["unknown.checkAgain"].tap()
        XCTAssertTrue(app.buttons["unknown.close"].waitForExistence(timeout: 10))
        app.buttons["unknown.close"].tap()
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €12.50")
    }

    // MARK: m05 Paid

    func testM05PaidClosesOnATap() {
        let app = launchTill(["checkout.paidStays"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m05.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m05.title").label.hasPrefix("Paid"))
        XCTAssertTrue(app.element("m05.title").label.contains("12.50"))
        XCTAssertEqual(app.element("m05.thanks").label, "Thank you, Anna")
        XCTAssertTrue(app.element("m05.receipt").exists)
        attachScreenshot(of: app, named: "m05-paid")

        app.element("m05.title").tap()
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
    }

    func testM05PaidClosesByItself() {
        let app = launchTill()

        app.charge("12.50")

        XCTAssertTrue(app.element("m05.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m05.title").waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
    }

    // MARK: m06 Confirm on your phone

    func testM06WaitsAndTheMerchantCanStopWaiting() {
        let app = launchTill(["checkout.stepUp"])

        app.charge("42")

        XCTAssertTrue(app.element("m06.title").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m06.title").label, "Confirm on your phone")
        XCTAssertTrue(app.element("m06.text").label.contains("42.00"))
        XCTAssertTrue(app.element("m06.waiting").exists)
        attachScreenshot(of: app, named: "m06-confirmOnPhone")

        app.buttons["m06.cancel"].tap()
        XCTAssertTrue(app.element("m06.stop.title").waitForExistence(timeout: 5))
        attachScreenshot(of: app, named: "m06-stopWaiting")
        app.buttons["m06.stop.keepWaiting"].tap()
        XCTAssertTrue(app.element("m06.stop.title").waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.element("m06.title").exists)

        app.buttons["m06.cancel"].tap()
        XCTAssertTrue(app.buttons["m06.stop.stopWaiting"].waitForExistence(timeout: 5))
        app.buttons["m06.stop.stopWaiting"].tap()
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €42")
    }

    func testM06PayerApproves() {
        let app = launchTill(["checkout.stepUp", "checkout.payerApproves"])

        app.charge("42")

        XCTAssertTrue(app.element("m06.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m05.title").waitForExistence(timeout: 15))
        attachScreenshot(of: app, named: "m05-paidAfterConfirmation")
    }

    func testM06PayerRejects() {
        let app = launchTill(["checkout.stepUp", "checkout.payerRejects"])

        app.charge("42")

        XCTAssertTrue(app.element("m06.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 15))
        XCTAssertEqual(app.element("m07.title").label, "Payment not approved")
        XCTAssertFalse(app.buttons["m07.tryAgain"].exists)
        XCTAssertTrue(app.buttons["m07.payAnotherWay"].exists)
        attachScreenshot(of: app, named: "m07-rejectedByPayer")
    }

    func testM06ThreeDSecureNotPassed() {
        let app = launchTill(["checkout.threeDS", "checkout.payerRejects"])

        app.charge("42")

        XCTAssertTrue(app.element("m06.title").waitForExistence(timeout: 10))
        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 15))
        XCTAssertEqual(app.element("m07.title").label, "The card payment didn't go through")
        XCTAssertFalse(app.buttons["m07.tryAgain"].exists)
        attachScreenshot(of: app, named: "m07-cardDeclined")
    }

    // MARK: m07 Not recognised

    func testM07NotRecognised() {
        let app = launchTill(["checkout.declined"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m07.title").label, "We couldn't confirm it's you")
        XCTAssertEqual(app.element("m07.text").label, "No money was taken.")
        XCTAssertTrue(app.buttons["m07.tryAgain"].exists)
        attachScreenshot(of: app, named: "m07-notRecognised")

        app.buttons["m07.payAnotherWay"].tap()
        XCTAssertTrue(app.element("m01.amount").waitForExistence(timeout: 5))
        XCTAssertEqual(app.element("m01.amount").label, "Amount, €0")
    }

    func testM07TryAgainStartsANewPayment() {
        // The slow backend keeps m04 on screen long enough to see the second attempt.
        let app = launchTill(["checkout.declined", "checkout.slowBackend"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 30))
        app.buttons["m07.tryAgain"].tap()
        XCTAssertTrue(app.element("m04.status").waitForExistence(timeout: 20))
        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 20))
    }

    func testM07CardDeclinedOffersNoRetry() {
        let app = launchTill(["checkout.cardDeclined"])

        app.charge("12.50")

        XCTAssertTrue(app.element("m07.title").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("m07.title").label, "The card payment didn't go through")
        XCTAssertFalse(app.buttons["m07.tryAgain"].exists)
        XCTAssertTrue(app.buttons["m07.payAnotherWay"].exists)
    }

    // MARK: Helpers

    /// Merchant mode with the keypad on screen.
    private func launchTill(_ scenarios: [String] = []) -> XCUIApplication {
        let app = launchApp(mode: "merchant", scenarios: scenarios)
        XCTAssertTrue(app.buttons["m01.key.1"].waitForExistence(timeout: 20))
        return app
    }
}

private extension XCUIApplication {
    /// Any kind of element: texts, headers and combined elements differ in type.
    func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Taps the keypad keys for e.g. "12.50".
    func type(_ amount: String) {
        for key in amount {
            buttons["m01.key.\(key == "." ? "point" : String(key))"].tap()
        }
    }

    func charge(_ amount: String) {
        type(amount)
        buttons["m01.charge"].tap()
    }
}
