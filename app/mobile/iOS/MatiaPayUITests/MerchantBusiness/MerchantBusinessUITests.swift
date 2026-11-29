import XCTest

// m08 Transactions and m09 Transaction details, on the demo backend.
// The default demo payments: MP-7Q4K-2291 paid €12.50 (Anna K.), MP-7Q4K-2289 declined (not recognised),
// MP-7Q4K-2288 refunded, MP-7Q4K-2286 the oldest of the six.

private let timeout: TimeInterval = 10

extension XCUIApplication {
    /// The element with the identifier, whatever its type.
    fileprivate func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The element with the identifier once its label holds the text.
    fileprivate func element(_ identifier: String, saying text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)).firstMatch
    }

    @MainActor
    fileprivate func openTransactions(file: StaticString = #filePath, line: UInt = #line) {
        let tab = tabBars.buttons["Transactions"]
        XCTAssertTrue(tab.waitForExistence(timeout: timeout), "the Transactions tab", file: file, line: line)
        tab.tap()
    }

    @MainActor
    fileprivate func openDetails(of paymentID: String, file: StaticString = #filePath, line: UInt = #line) {
        openTransactions(file: file, line: line)
        let row = element("m08.row.\(paymentID)")
        XCTAssertTrue(row.waitForExistence(timeout: timeout), "the row of \(paymentID)", file: file, line: line)
        row.tap()
        XCTAssertTrue(element("m09.amount").waitForExistence(timeout: timeout), "m09 opens", file: file, line: line)
    }

    /// The destructive button of the "Refund €…?" alert. A system alert may not carry the identifier
    /// of its SwiftUI button, so the label is accepted too.
    fileprivate var confirmRefundButton: XCUIElement {
        alerts.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "m09.refund.confirm", "Refund")).firstMatch
    }
}

final class TransactionsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testListShowsTheTotalAndARowPerPayment() {
        let app = launchApp(mode: "merchant", scenarios: ["business.today"])
        app.openTransactions()

        XCTAssertTrue(app.element("m08.title", saying: "Today").waitForExistence(timeout: timeout))
        // Two paid payments today: €12.50 and €42.00. Declined, refunded and waiting ones are not in the total.
        XCTAssertTrue(app.element("m08.total", saying: "€54.50").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.element("m08.total", saying: "2 payments").exists)

        XCTAssertTrue(app.element("m08.row.MP-7Q4K-3004", saying: "Anna K., Paid, €12.50").exists)
        // The real backend sends no customer name today.
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-3003", saying: "customer unknown, Paid, €42.00").exists)
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-3002", saying: "Declined, €6.00").exists)
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-3001", saying: "Nikos A., Refunded, €18.40").exists)
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-3005", saying: "Waiting, €9.90").exists)
        // A payment still in progress on the Charge tab is not listed.
        XCTAssertFalse(app.element("m08.row.MP-7Q4K-3006").exists)
        XCTAssertFalse(app.element("m08.empty").exists)
        attachScreenshot(of: app, named: "m08-transactions")
    }

    @MainActor
    func testListLoadsTheNextPagesAndOlderDays() {
        let app = launchApp(mode: "merchant", scenarios: ["business.pages"])
        app.openTransactions()

        XCTAssertTrue(app.element("m08.row.MP-7Q4K-2291").waitForExistence(timeout: timeout))
        // The oldest payment is on the third page of two.
        let oldest = app.element("m08.row.MP-7Q4K-2286")
        if !oldest.waitForExistence(timeout: timeout) { app.swipeUp() }
        XCTAssertTrue(oldest.waitForExistence(timeout: timeout))
        attachScreenshot(of: app, named: "m08-older-days")
    }

    @MainActor
    func testListIsThereAgainAfterAVisitToTheChargeTab() {
        let app = launchApp(mode: "merchant")
        app.openTransactions()
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-2291").waitForExistence(timeout: timeout))

        app.tabBars.buttons["Charge"].tap()
        app.openTransactions()

        XCTAssertTrue(app.element("m08.row.MP-7Q4K-2291").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.element("m08.title").exists)
    }

    @MainActor
    func testEmptyList() {
        let app = launchApp(mode: "merchant", scenarios: ["business.empty"])
        app.openTransactions()

        XCTAssertTrue(app.element("m08.empty", saying: "No payments yet").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.element("m08.total", saying: "€0.00").exists)
        XCTAssertTrue(app.element("m08.total", saying: "0 payments").exists)
        attachScreenshot(of: app, named: "m08-empty")
    }

    @MainActor
    func testFailedLoadOffersARetry() {
        let app = launchApp(mode: "merchant", scenarios: ["business.loadFails"])
        app.openTransactions()

        let retry = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "loadFailed.retry", "Try again")).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.element("m08.total").exists)
        attachScreenshot(of: app, named: "m08-load-failed")

        // The demo backend keeps refusing, so the retry ends in the same state; that a retry which gets
        // an answer shows the list is a unit test (aFailedFirstLoadCanBeTriedAgain).
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.tabBars.buttons["Charge"].exists)
    }
}

final class TransactionDetailsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPaidPaymentIsRefundedThroughTheDialog() {
        let app = launchApp(mode: "merchant")
        app.openDetails(of: "MP-7Q4K-2291")

        XCTAssertTrue(app.element("m09.title").exists || app.navigationBars["Payment"].exists)
        XCTAssertTrue(app.element("m09.amount", saying: "€12.50").exists)
        XCTAssertTrue(app.element("m09.status", saying: "Paid").exists)
        XCTAssertTrue(app.element("m09.date", saying: "Today").exists || app.element("m09.date", saying: "Yesterday").exists)
        XCTAssertTrue(app.element("m09.customer", saying: "Anna K.").exists)
        XCTAssertTrue(app.element("m09.paymentID", saying: "MP-7Q4K-2291").exists)
        XCTAssertTrue(app.element("m09.verification.gesture").exists)
        XCTAssertTrue(app.element("m09.verification.livePerson").exists)
        XCTAssertTrue(app.element("m09.verification.faceMatch").exists)
        XCTAssertFalse(app.element("m09.reason").exists)
        // m09 hides the tab bar.
        XCTAssertFalse(app.tabBars.buttons["Charge"].isHittable)
        attachScreenshot(of: app, named: "m09-details")

        // Cancel keeps the payment paid.
        app.element("m09.refund").tap()
        let dialog = app.alerts["Refund €12.50?"]
        XCTAssertTrue(dialog.waitForExistence(timeout: timeout))
        attachScreenshot(of: app, named: "m09-refund-confirm")
        dialog.buttons["Cancel"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(app.element("m09.status", saying: "Paid").exists)

        app.element("m09.refund").tap()
        XCTAssertTrue(app.confirmRefundButton.waitForExistence(timeout: timeout))
        app.confirmRefundButton.tap()

        XCTAssertTrue(app.element("m09.status", saying: "Refunded").waitForExistence(timeout: timeout))
        XCTAssertTrue(app.element("m09.refund").waitForNonExistence(timeout: timeout))
        // A refunded payment still passed the three checks.
        XCTAssertTrue(app.element("m09.verification.faceMatch").exists)
        attachScreenshot(of: app, named: "m09-refunded")

        // Back on m08 the row follows.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.element("m08.row.MP-7Q4K-2291", saying: "Refunded").waitForExistence(timeout: timeout))
    }

    @MainActor
    func testDeclinedPaymentShowsTheReasonAndNoRefund() {
        let app = launchApp(mode: "merchant")
        app.openDetails(of: "MP-7Q4K-2289")

        XCTAssertTrue(app.element("m09.amount", saying: "€23.90").exists)
        XCTAssertTrue(app.element("m09.status", saying: "Declined").exists)
        XCTAssertTrue(app.element("m09.reason", saying: "Not recognised").exists)
        XCTAssertTrue(app.element("m09.customer", saying: "unknown").exists)
        XCTAssertFalse(app.element("m09.refund").exists)
        // Nothing may hint at which check failed.
        XCTAssertFalse(app.element("m09.verification.gesture").exists)
        attachScreenshot(of: app, named: "m09-declined")
    }

    @MainActor
    func testRefundedPaymentHasNoRefundButton() {
        let app = launchApp(mode: "merchant")
        app.openDetails(of: "MP-7Q4K-2288")

        XCTAssertTrue(app.element("m09.status", saying: "Refunded").exists)
        XCTAssertFalse(app.element("m09.refund").exists)
        XCTAssertTrue(app.element("m09.verification.gesture").exists)
    }

    @MainActor
    func testFailedRefundShowsAnAlertWithRetry() {
        let app = launchApp(mode: "merchant", scenarios: ["business.refundFails"])
        app.openDetails(of: "MP-7Q4K-2291")

        app.element("m09.refund").tap()
        XCTAssertTrue(app.confirmRefundButton.waitForExistence(timeout: timeout))
        app.confirmRefundButton.tap()

        let alert = app.alerts["Refund didn't go through"]
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Nothing was refunded. Try again."].exists)
        attachScreenshot(of: app, named: "m09-refund-failed")

        // The demo backend keeps refusing: the retry asks again and the alert comes back.
        alert.buttons["Try again"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: timeout))
        alert.buttons["Cancel"].tap()

        XCTAssertTrue(alert.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(app.element("m09.status", saying: "Paid").exists)
        XCTAssertTrue(app.element("m09.refund").exists)
    }
}
