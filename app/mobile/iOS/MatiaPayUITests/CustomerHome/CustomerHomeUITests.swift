import XCTest

/// c10 History, c08 Confirm payment and c09 Payment done, on the demo backend with the "enrolled"
/// account (face pay on). The scenarios are in CustomerHomeScenarios.swift.
final class CustomerHomeUITests: XCTestCase {
    /// `CustomerHomeScenarios.waitingPaymentID`: the payment the "waiting" scenarios put on top.
    private let waitingID = "MP-7Q4K-2300"
    private let timeout: TimeInterval = 10

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: c10 History

    @MainActor
    func testHistoryListsPaymentsWithTheirStatus() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled"])

        assertShown("c10.title", "c10.menu", "c10.row.MP-7Q4K-2291", "c10.row.MP-7Q4K-2288", "c10.row.MP-7Q4K-2286", in: app)
        XCTAssertEqual(element("c10.row.MP-7Q4K-2288", in: app).value as? String, "Refunded")
        XCTAssertEqual(element("c10.row.MP-7Q4K-2286", in: app).value as? String, "Declined")
        XCTAssertFalse(element("c08.amount", in: app).exists, "nothing waits for the customer")
        attachScreenshot(of: app, named: "c10-history")
    }

    @MainActor
    func testHistoryLoadsTheNextPage() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.paged"])

        // Two rows a page: the third row is there only when the second page was loaded.
        assertShown("c10.row.MP-7Q4K-2291", "c10.row.MP-7Q4K-2288", "c10.row.MP-7Q4K-2286", in: app)
        attachScreenshot(of: app, named: "c10-history-paged")
    }

    @MainActor
    func testEmptyHistory() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.empty"])

        assertShown("c10.title", "c10.menu", "c10.empty", in: app)
        attachScreenshot(of: app, named: "c10-empty")
    }

    @MainActor
    func testFailedLoadOffersToTryAgainAndKeepsTheMenu() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.loadFails"])

        assertShown("c10.title", "c10.menu", "loadFailed.retry", in: app)
        attachScreenshot(of: app, named: "c10-load-failed")

        element("loadFailed.retry", in: app).tap()
        assertShown("loadFailed.retry", in: app)
    }

    @MainActor
    func testMenuOffersBothAccountActions() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled"])

        openMenu(in: app)

        assertShown("c10.menu.removeCard", "c10.menu.deleteFaceData", in: app)
        attachScreenshot(of: app, named: "c10-menu")
    }

    @MainActor
    func testRemoveCardAsksFirstAndThenLeavesHome() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled"])
        openMenu(in: app)
        element("c10.menu.removeCard", in: app).tap()

        let confirm = dialogButton("c10.removeCard.confirm", label: "Remove card", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout), "the dialog did not open")
        XCTAssertTrue(element("c10.title", in: app).exists, "nothing is removed before the dialog is answered")
        attachScreenshot(of: app, named: "c10-remove-card-dialog")

        confirm.tap()
        // Face pay is off without a card: the customer is back in enrolment.
        XCTAssertTrue(element("c10.title", in: app).waitForNonExistence(timeout: timeout))
        attachScreenshot(of: app, named: "c10-remove-card-done")
    }

    @MainActor
    func testDeleteFaceDataAsksFirstAndThenLeavesHome() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled"])
        openMenu(in: app)
        element("c10.menu.deleteFaceData", in: app).tap()

        let confirm = dialogButton("c10.deleteFaceData.confirm", label: "Delete my face data", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout), "the dialog did not open")
        XCTAssertTrue(element("c10.title", in: app).exists, "nothing is deleted before the dialog is answered")
        attachScreenshot(of: app, named: "c10-delete-face-data-dialog")

        confirm.tap()
        XCTAssertTrue(element("c10.title", in: app).waitForNonExistence(timeout: timeout))
        attachScreenshot(of: app, named: "c10-delete-face-data-done")
    }

    @MainActor
    func testFailedRemoveCardKeepsHomeAndOffersToTryAgain() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.removeCardFails"])
        openMenu(in: app)
        element("c10.menu.removeCard", in: app).tap()
        let confirm = dialogButton("c10.removeCard.confirm", label: "Remove card", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout), "the dialog did not open")
        confirm.tap()

        let retry = dialogButton("c10.actionFailed.retry", label: "Try again", in: app)
        XCTAssertTrue(retry.waitForExistence(timeout: timeout), "the failure alert did not open")
        attachScreenshot(of: app, named: "c10-remove-card-failed")

        // It fails again in this scenario: home stays.
        retry.tap()
        XCTAssertTrue(element("c10.title", in: app).waitForExistence(timeout: timeout))
    }

    @MainActor
    func testFailedDeleteFaceDataKeepsHomeAndOffersToTryAgain() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.deleteFaceDataFails"])
        openMenu(in: app)
        element("c10.menu.deleteFaceData", in: app).tap()
        let confirm = dialogButton("c10.deleteFaceData.confirm", label: "Delete my face data", in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout), "the dialog did not open")
        confirm.tap()

        XCTAssertTrue(dialogButton("c10.actionFailed.retry", label: "Try again", in: app).waitForExistence(timeout: timeout), "the failure alert did not open")
        XCTAssertTrue(element("c10.title", in: app).exists)
        attachScreenshot(of: app, named: "c10-delete-face-data-failed")
    }

    // MARK: c08 Confirm payment

    @MainActor
    func testWaitingStepUpOpensTheSheetAndConfirmingPays() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingStepUp"])

        assertShown("c08.merchant", "c08.amount", "c08.question", "c08.approve", "c08.reject", in: app)
        XCTAssertFalse(element("c08.threeDS", in: app).exists)
        attachScreenshot(of: app, named: "c08-confirm")

        element("c08.approve", in: app).tap()

        assertShown("c09.title", in: app)
        XCTAssertTrue(element("c08.approve", in: app).waitForNonExistence(timeout: timeout), "the sheet closes on a final payment")
    }

    @MainActor
    func testRejectingAStepUpReturnsToTheHistoryAsDeclined() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingStepUp"])
        assertShown("c08.reject", in: app)

        element("c08.reject", in: app).tap()

        XCTAssertTrue(element("c08.reject", in: app).waitForNonExistence(timeout: timeout), "the sheet closes on a final payment")
        assertValue("Declined", of: "c10.row.\(waitingID)", in: app)
        XCTAssertFalse(element("c09.title", in: app).exists)
        attachScreenshot(of: app, named: "c10-step-up-rejected")
    }

    @MainActor
    func testFailedAnswerShowsAnErrorAndCanBeSentAgain() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingStepUp", "customerHome.confirmFails"])
        assertShown("c08.approve", in: app)

        element("c08.approve", in: app).tap()

        assertShown("c08.error", "c08.approve", "c08.reject", in: app)
        attachScreenshot(of: app, named: "c08-confirm-failed")

        // It fails again in this scenario: the sheet and its error stay.
        element("c08.approve", in: app).tap()
        assertShown("c08.error", "c08.approve", in: app)
        XCTAssertFalse(element("c09.title", in: app).exists)
    }

    @MainActor
    func testBankCheckVariantPaysThroughTheBanksScreen() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingThreeDS"])

        assertShown("c08.merchant", "c08.amount", "c08.question", "c08.threeDS", in: app)
        XCTAssertFalse(element("c08.approve", in: app).exists, "the bank's check is not ours to answer")
        XCTAssertFalse(element("c08.reject", in: app).exists, "the bank's check is not ours to answer")
        attachScreenshot(of: app, named: "c08-three-ds")

        element("c08.threeDS", in: app).tap()

        assertShown("c09.title", "c09.done", in: app)
        attachScreenshot(of: app, named: "c09-done-after-three-ds")
    }

    @MainActor
    func testFailedBankCheckReturnsToTheHistoryAsDeclined() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingThreeDS", "customerHome.threeDSFails"])
        assertShown("c08.threeDS", in: app)

        element("c08.threeDS", in: app).tap()

        XCTAssertTrue(element("c08.threeDS", in: app).waitForNonExistence(timeout: timeout), "the sheet closes on a final payment")
        assertValue("Declined", of: "c10.row.\(waitingID)", in: app)
        XCTAssertFalse(element("c09.title", in: app).exists)
        attachScreenshot(of: app, named: "c10-three-ds-declined")
    }

    @MainActor
    func testClosedBankScreenKeepsTheRequestOpen() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingThreeDS", "customerHome.threeDSCancelled"])
        assertShown("c08.threeDS", in: app)

        element("c08.threeDS", in: app).tap()

        // The bank's screen closed without an answer: nothing was paid and the button is there again.
        XCTAssertFalse(element("c09.title", in: app).waitForExistence(timeout: 3))
        assertShown("c08.threeDS", in: app)
        XCTAssertTrue(element("c08.threeDS", in: app).isEnabled)
        attachScreenshot(of: app, named: "c08-three-ds-cancelled")
    }

    // MARK: c09 Payment done

    @MainActor
    func testPaymentDoneShowsThePaymentAndReturnsToTheHistory() {
        let app = launchApp(mode: "customer", scenarios: ["enrolled", "customerHome.waitingStepUp"])
        assertShown("c08.approve", in: app)
        element("c08.approve", in: app).tap()

        assertShown("c09.title", "c09.time", "c09.card", "c09.verifiedBy", "c09.done", in: app)
        XCTAssertTrue(element("c08.approve", in: app).waitForNonExistence(timeout: timeout))
        attachScreenshot(of: app, named: "c09-done")

        element("c09.done", in: app).tap()

        assertShown("c10.title", "c10.row.\(waitingID)", in: app)
        XCTAssertFalse(element("c09.title", in: app).exists)
        // The payment is answered: several rounds of the 3 s watch must not bring the sheet back.
        XCTAssertFalse(element("c08.amount", in: app).waitForExistence(timeout: 7))
        XCTAssertNotEqual(element("c10.row.\(waitingID)", in: app).value as? String, "Waiting", "the row shows the payment as paid")
        attachScreenshot(of: app, named: "c10-history-after-payment")
    }

    // MARK: Helpers

    /// Whatever kind of element SwiftUI made of the view with this identifier.
    @MainActor
    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// A button of a system dialog or alert. SwiftUI does not always pass identifiers on to those,
    /// so the label is the fallback; the menu item with the same label is not meant.
    @MainActor
    private func dialogButton(_ id: String, label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR (label == %@ AND NOT (identifier BEGINSWITH 'c10.menu'))", id, label)).firstMatch
    }

    @MainActor
    private func assertShown(_ ids: String..., in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for id in ids {
            XCTAssertTrue(element(id, in: app).waitForExistence(timeout: timeout), "\(id) is not on screen", file: file, line: line)
        }
    }

    /// Waits for the accessibility value of an element: the status of a history row.
    @MainActor
    private func assertValue(_ value: String, of id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element(id, in: app))
        XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: timeout), .completed, "\(id) did not become \(value)", file: file, line: line)
    }

    @MainActor
    private func openMenu(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        assertShown("c10.menu", in: app, file: file, line: line)
        element("c10.menu", in: app).tap()
    }
}
