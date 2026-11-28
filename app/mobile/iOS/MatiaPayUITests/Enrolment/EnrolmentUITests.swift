import XCTest

/// The enrolment screens c01-c07 on the demo backend, the scripted camera and the scripted JCC form.
/// Scenario names: MatiaPay/Features/Enrolment/EnrolmentScenarios.swift.
final class EnrolmentUITests: XCTestCase {
    private let timeout: TimeInterval = 15

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: c01 Welcome

    @MainActor
    func testC01Welcome() {
        let app = launchApp(mode: "customer")

        XCTAssertEqual(text("c01.title", in: app), "Pay with your face")
        XCTAssertEqual(text("c01.subtitle", in: app), "No card, no phone, no PIN at the till.")
        XCTAssertEqual(text("c01.point.till", in: app), "Nothing to take out at the till")
        XCTAssertEqual(text("c01.point.gesture", in: app), "A gesture you make in the moment confirms it's you")
        XCTAssertEqual(text("c01.point.faceData", in: app), "Face data encrypted, delete it anytime")
        XCTAssertTrue(app.buttons["c01.getStarted"].isEnabled)
        attachScreenshot(of: app, named: "c01-welcome")

        app.buttons["c01.getStarted"].tap()

        XCTAssertEqual(text("c02.title", in: app), "Before we start")
    }

    // MARK: c02 Consent

    @MainActor
    func testC02Consent() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.documentNotRead"])
        waitFor("c01.getStarted", in: app).tap()

        XCTAssertEqual(text("c02.title", in: app), "Before we start")
        XCTAssertEqual(text("c02.subtitle", in: app), "Turn on each item to continue. Nothing is collected until you do.")
        XCTAssertEqual(text("c02.footnote", in: app), "You can delete your face data anytime from the menu in the app.")
        XCTAssertEqual(text("c02.text.faceData", in: app), "We turn your selfie into a face template to recognise you at checkout.")
        // Nothing is on at first, and two of three are not enough.
        for toggle in ["c02.toggle.faceData", "c02.toggle.governmentID", "c02.toggle.enrolmentPhoto"] {
            XCTAssertEqual(app.switches[toggle].value as? String, "0", toggle)
        }
        XCTAssertFalse(app.buttons["c02.continue"].isEnabled)
        turnOn("c02.toggle.faceData", in: app)
        turnOn("c02.toggle.governmentID", in: app)
        XCTAssertFalse(app.buttons["c02.continue"].isEnabled)
        attachScreenshot(of: app, named: "c02-consent")

        waitFor("c02.learnMore.faceData", in: app).tap()
        XCTAssertEqual(text("c02.learnMore.title", in: app), "Face data")
        attachScreenshot(of: app, named: "c02-learn-more")
        app.buttons["c02.learnMore.close"].tap()
        XCTAssertTrue(app.buttons["c02.learnMore.close"].waitForNonExistence(timeout: timeout))

        // Back leads to c01; coming back starts with everything off again.
        tapNavigationButton("c02.back", in: app)
        waitFor("c01.getStarted", in: app).tap()
        XCTAssertFalse(waitFor("c02.continue", in: app).isEnabled)
        turnOn("c02.toggle.faceData", in: app)
        turnOn("c02.toggle.governmentID", in: app)
        turnOn("c02.toggle.enrolmentPhoto", in: app)
        XCTAssertTrue(app.buttons["c02.continue"].isEnabled)
        attachScreenshot(of: app, named: "c02-consent-all-on")

        app.buttons["c02.continue"].tap()

        XCTAssertEqual(text("c03.title", in: app), "Scan your ID")
    }

    @MainActor
    func testC02ConsentFailureCanBeRetried() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.consentFails"])
        waitFor("c01.getStarted", in: app).tap()
        turnOn("c02.toggle.faceData", in: app)
        turnOn("c02.toggle.governmentID", in: app)
        turnOn("c02.toggle.enrolmentPhoto", in: app)

        app.buttons["c02.continue"].tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        XCTAssertTrue(alert.staticTexts["Can't reach MatiaPay"].exists)
        XCTAssertTrue(alert.buttons["Try again"].exists)
        attachScreenshot(of: app, named: "c02-error")

        alert.buttons["Cancel"].tap()

        // The screen is as it was: all three still on.
        XCTAssertTrue(alert.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(waitFor("c02.continue", in: app).isEnabled)
    }

    // MARK: c03 ID scan

    @MainActor
    func testC03IDScan() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atIDScan", "enrolment.documentNotRead"])

        XCTAssertEqual(text("c03.title", in: app), "Scan your ID")
        XCTAssertEqual(text("c03.headline", in: app), "Scan the photo page of your passport or ID card")
        XCTAssertEqual(text("c03.hint", in: app), "Good light, no glare")
        XCTAssertEqual(text("c03.status", in: app), "Fit the page in the frame")
        attachScreenshot(of: app, named: "c03-id-scan")

        // Close leads to c01, and "Get started" resumes at the scan.
        tapNavigationButton("c03.close", in: app)
        waitFor("c01.getStarted", in: app).tap()

        waitFor("c03.headline", in: app)
    }

    @MainActor
    func testC03RejectedDocument() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atIDScan", "enrolment.idRejected"])

        XCTAssertEqual(text("c03.rejected.title", in: app), "We couldn't accept this document")
        XCTAssertEqual(
            text("c03.rejected.text", in: app),
            "Check that it has not expired and that the photo and the bottom lines are sharp, without glare."
        )
        XCTAssertEqual(app.buttons["c03.rejected.primary"].label, "Try again")
        attachScreenshot(of: app, named: "c03-rejected")

        app.buttons["c03.rejected.primary"].tap()

        // The scan runs again; this demo backend rejects the document every time.
        waitFor("c03.rejected.title", in: app)
    }

    @MainActor
    func testC03DocumentInReview() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.idInReview", "enrolment.documentNotRead"])

        XCTAssertEqual(text("c03.inReview.title", in: app), "We're checking your details")
        XCTAssertEqual(app.buttons["c03.inReview.primary"].label, "Check again")
        XCTAssertEqual(app.buttons["c03.inReview.secondary"].label, "Scan another document")
        attachScreenshot(of: app, named: "c03-in-review")

        // Nobody reviews yet: "Check again" finds the same state.
        app.buttons["c03.inReview.primary"].tap()
        waitFor("c03.inReview.title", in: app)

        app.buttons["c03.inReview.secondary"].tap()

        waitFor("c03.headline", in: app)
    }

    @MainActor
    func testC03CameraDenied() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atIDScan", "enrolment.cameraDenied"])

        XCTAssertEqual(text("cameraDenied.title", in: app), "Allow camera access")
        XCTAssertEqual(text("cameraDenied.text", in: app), "MatiaPay needs the camera to scan your ID and take your selfie.")
        // Not tapped: it leaves the app for Settings.
        XCTAssertEqual(app.buttons["cameraDenied.primary"].label, "Open Settings")
        attachScreenshot(of: app, named: "c03-camera-denied")

        app.buttons["cameraDenied.secondary"].tap()

        waitFor("c01.title", in: app)
    }

    // MARK: c05 Selfie

    @MainActor
    func testC05Selfie() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atSelfie", "enrolment.selfieNotCompleted"])

        XCTAssertEqual(text("c05.step", in: app), "Look straight at the camera")
        XCTAssertEqual(text("c05.caption", in: app), "We match your selfie to your ID photo.")
        attachScreenshot(of: app, named: "c05-selfie")

        tapNavigationButton("c05.close", in: app)

        waitFor("c01.title", in: app)
    }

    @MainActor
    func testC05RejectedSelfie() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atSelfie", "enrolment.selfieRejected", "enrolment.documentNotRead"])

        XCTAssertEqual(text("c05.rejected.title", in: app), "We couldn't confirm it's you")
        XCTAssertEqual(text("c05.rejected.text", in: app), "Make sure your face is well lit and nobody else is in the picture.")
        XCTAssertEqual(app.buttons["c05.rejected.primary"].label, "Try again")
        XCTAssertEqual(app.buttons["c05.rejected.secondary"].label, "Scan ID again")
        attachScreenshot(of: app, named: "c05-rejected")

        app.buttons["c05.rejected.secondary"].tap()

        waitFor("c03.headline", in: app)
    }

    @MainActor
    func testC05FaceInReview() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.faceInReview"])

        XCTAssertEqual(text("c05.inReview.title", in: app), "We're checking your details")
        XCTAssertEqual(app.buttons["c05.inReview.primary"].label, "Check again")
        XCTAssertEqual(app.buttons["c05.inReview.secondary"].label, "Delete my face data")
        attachScreenshot(of: app, named: "c05-in-review")

        app.buttons["c05.inReview.primary"].tap()

        waitFor("c05.inReview.title", in: app)
    }

    // MARK: c06 Link card

    @MainActor
    func testC06LinkCard() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atCard"])

        XCTAssertEqual(text("c06.title", in: app), "Add a card for face payments")
        waitFor("c06.point.cardNumber", in: app)
        waitFor("c06.point.bank", in: app)
        XCTAssertEqual(text("c06.footer", in: app), "Visa and Mastercard")
        XCTAssertEqual(app.buttons["c06.addCard"].label, "Add card")
        attachScreenshot(of: app, named: "c06-link-card")

        // Back leads to c01, and "Get started" resumes at the card.
        tapNavigationButton("c06.back", in: app)
        waitFor("c01.getStarted", in: app).tap()
        waitFor("c06.addCard", in: app).tap()

        XCTAssertEqual(text("c07.title", in: app), "Face pay is ready")
    }

    /// What the real backend does today: JCC's sandbox cannot store a card, StartCardLink fails.
    @MainActor
    func testC06CardLinkFails() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atCard", "enrolment.cardLinkFails"])

        waitFor("c06.addCard", in: app).tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        XCTAssertTrue(alert.staticTexts["Something went wrong"].exists)
        attachScreenshot(of: app, named: "c06-error")

        // "Try again" asks again and fails again.
        alert.buttons["Try again"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: timeout))
        app.alerts.buttons["Cancel"].tap()

        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: timeout))
        XCTAssertEqual(text("c06.title", in: app), "Add a card for face payments")
        XCTAssertTrue(app.buttons["c06.addCard"].isEnabled)
    }

    // MARK: c07 Face pay ready

    @MainActor
    func testC07FacePayReady() {
        let app = launchApp(mode: "customer", scenarios: ["enrolment.atCard"])
        waitFor("c06.addCard", in: app).tap()

        XCTAssertEqual(text("c07.title", in: app), "Face pay is ready")
        XCTAssertEqual(text("c07.card", in: app), "Card, Visa ending in 1111")
        XCTAssertEqual(text("c07.step1", in: app), "Step 1, Tell the cashier you pay by face")
        XCTAssertEqual(text("c07.step2", in: app), "Step 2, Look at their iPhone")
        XCTAssertEqual(text("c07.step3", in: app), "Step 3, Show the gesture on the screen")
        attachScreenshot(of: app, named: "c07-face-pay-ready")

        app.buttons["c07.done"].tap()

        // Enrolment is over: the customer home takes the screen.
        XCTAssertTrue(app.buttons["c07.done"].waitForNonExistence(timeout: timeout))
    }

    // MARK: c01 to c07

    @MainActor
    func testWholeEnrolment() {
        let app = launchApp(mode: "customer")

        waitFor("c01.title", in: app)
        attachScreenshot(of: app, named: "flow-c01-welcome")
        app.buttons["c01.getStarted"].tap()

        waitFor("c02.title", in: app)
        turnOn("c02.toggle.faceData", in: app)
        turnOn("c02.toggle.governmentID", in: app)
        turnOn("c02.toggle.enrolmentPhoto", in: app)
        attachScreenshot(of: app, named: "flow-c02-consent")
        app.buttons["c02.continue"].tap()

        // c03 and c05 need no tap: the scripted camera reads the document and completes the head turn.
        waitFor("c06.title", in: app)
        attachScreenshot(of: app, named: "flow-c06-link-card")
        app.buttons["c06.addCard"].tap()

        XCTAssertEqual(text("c07.title", in: app), "Face pay is ready")
        attachScreenshot(of: app, named: "flow-c07-face-pay-ready")
        app.buttons["c07.done"].tap()

        XCTAssertTrue(app.buttons["c07.done"].waitForNonExistence(timeout: timeout))
    }

    // MARK: Helpers

    /// The element with the identifier, whatever its type, once it is on screen.
    @MainActor
    @discardableResult
    private func waitFor(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(identifier) is not on screen", file: file, line: line)
        return element
    }

    /// What VoiceOver reads for the element.
    @MainActor
    private func text(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> String {
        waitFor(identifier, in: app, file: file, line: line).label
    }

    @MainActor
    private func turnOn(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let toggle = app.switches[identifier]
        XCTAssertTrue(toggle.waitForExistence(timeout: timeout), "\(identifier) is not on screen", file: file, line: line)
        toggle.tap()
        // A switch that reports a wider frame than its knob flips only on a tap at its trailing end.
        if !hasValue(toggle, "1", within: 2) {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertTrue(hasValue(toggle, "1", within: timeout), "\(identifier) did not turn on", file: file, line: line)
    }

    @MainActor
    private func hasValue(_ element: XCUIElement, _ value: String, within seconds: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: seconds) == .completed
    }

    /// Taps a top-left back or close button below its centre: the debug "Shake" button of UI tests
    /// lies over the top-left corner of the screen.
    @MainActor
    private func tapNavigationButton(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(identifier, in: app, file: file, line: line).coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7)).tap()
    }
}
