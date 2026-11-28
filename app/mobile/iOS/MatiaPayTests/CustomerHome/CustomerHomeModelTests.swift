import Foundation
import MatiaPayAPI
import Testing

@testable import MatiaPay

/// c10, c08 and c09 behind their views, on the demo backend with an enrolled customer.
@MainActor
@Suite struct CustomerHomeModelTests {
    private typealias Confirmation = CustomerHomeModel.Confirmation

    private let waitingID = CustomerHomeScenarios.waitingPaymentID
    private let down = APIError.unavailable("connection refused")
    private let demo: Demo
    private let session: CustomerSession

    init() async {
        let demo = Demo()
        demo.backend.delay = .zero
        demo.apply(scenario: "enrolled")
        let session = CustomerSession(api: demo.backend)
        await session.load()
        self.demo = demo
        self.session = session
    }

    /// The model with no waiting between tries; `api` replaces the demo backend where a test scripts an answer.
    private func makeModel(api: (any CustomerAPI)? = nil) -> CustomerHomeModel {
        CustomerHomeModel(session: session, api: api ?? demo.backend, jcc: demo.jcc, pollInterval: .milliseconds(1), settleInterval: .zero, settleAttempts: 3)
    }

    /// What ListPayments gives the demo customer right now, newest first.
    private var listed: [CustomerPayment] {
        demo.backend.payments.filter(\.isDemoCustomers).map(\.customerView)
    }

    private func listedPayment(_ id: String) throws -> CustomerPayment {
        try #require(listed.first { $0.id == id })
    }

    /// Waits for something a background task does, without a fixed sleep.
    private func eventually(_ condition: () -> Bool) async throws {
        var tries = 0
        while !condition(), tries < 2000 {
            tries += 1
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(condition())
    }

    // MARK: c10 history

    @Test func loadsTheHistoryNewestFirst() async {
        let model = makeModel()

        await model.reload()

        #expect(model.phase == .loaded)
        #expect(model.payments.map(\.id) == ["MP-7Q4K-2291", "MP-7Q4K-2288", "MP-7Q4K-2286"])
        #expect(model.payments == listed)
        #expect(!model.hasMore)
    }

    @Test func loadsTheNextPageAtTheEndOfTheList() async {
        demo.apply(scenario: "customerHome.paged")
        let model = makeModel()

        await model.reload()
        #expect(model.payments == Array(listed.prefix(2)))
        #expect(model.hasMore)

        await model.loadMore()
        #expect(model.payments == listed)
        #expect(!model.hasMore)
    }

    @Test func aNewPaymentNeitherRepeatsARowNorIsMissed() async {
        demo.apply(scenario: "customerHome.paged")
        let model = makeModel()
        await model.reload()
        // Paid at another till since the first page: every later payment moved down by a row.
        demo.backend.payments.insert(DemoPayment(id: "MP-7Q4K-2400", amountMinor: 830, status: .paid, createdAt: .now), at: 0)

        await model.loadMore()
        #expect(model.payments.map(\.id) == ["MP-7Q4K-2291", "MP-7Q4K-2288", "MP-7Q4K-2286"])

        await model.poll()
        #expect(model.payments == listed)
    }

    @Test func refreshReplacesTheList() async {
        let model = makeModel()
        await model.reload()
        demo.backend.payments[0].status = .refunded

        await model.reload()

        #expect(model.payments == listed)
        #expect(model.refreshError == nil)
    }

    @Test func emptyHistory() async {
        demo.apply(scenario: "customerHome.empty")
        let model = makeModel()

        await model.reload()

        #expect(model.phase == .loaded)
        #expect(model.payments == [])
    }

    @Test func failedFirstLoadCanBeTriedAgain() async {
        demo.apply(scenario: "customerHome.loadFails")
        let model = makeModel()

        await model.reload()
        #expect(model.phase == .failed(down))

        demo.backend.failures = [:]
        await model.reload()
        #expect(model.phase == .loaded)
        #expect(model.payments == listed)
    }

    @Test func failedRefreshKeepsTheList() async {
        let model = makeModel()
        await model.reload()
        demo.backend.failures[.customerPayments] = down

        await model.reload()
        #expect(model.phase == .loaded)
        #expect(model.payments == listed)
        #expect(model.refreshError == down)

        demo.backend.failures = [:]
        await model.poll()
        #expect(model.refreshError == nil)
    }

    @Test func asksAgainForARowThatWaits() async {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let model = makeModel()

        await model.reload()

        // GetAccount is the session's; only GetPayment brings a waiting payment up to date.
        #expect(demo.backend.calls == [.account, .customerPayments, .customerPayment])
    }

    // MARK: Finding a waiting payment

    @Test func pollOpensTheSheetForAWaitingPayment() async throws {
        let model = makeModel()
        await model.reload()
        #expect(model.confirmation == nil)
        demo.apply(scenario: "customerHome.waitingStepUp")

        await model.poll()

        #expect(model.confirmation == Confirmation(payment: try listedPayment(waitingID)))
        #expect(model.payments == listed)
    }

    @Test func watchLoadsAndThenFindsAWaitingPayment() async throws {
        let model = makeModel()

        let watch = Task { await model.watch() }
        try await eventually { model.phase == .loaded }
        demo.apply(scenario: "customerHome.waitingStepUp")
        try await eventually { model.confirmation != nil }
        watch.cancel()
        await watch.value

        #expect(model.confirmation == Confirmation(payment: try listedPayment(waitingID)))
    }

    @Test func aSheetSwipedAwayComesBackOnlyFromItsRow() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let model = makeModel()
        await model.reload()
        let waiting = try listedPayment(waitingID)
        #expect(model.confirmation == Confirmation(payment: waiting))

        model.dismissConfirmation()
        await model.poll()
        #expect(model.confirmation == nil)

        model.open(waiting)
        #expect(model.confirmation == Confirmation(payment: waiting))
    }

    @Test func aRequestThatEndedElsewhereClosesTheSheet() async {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let model = makeModel()
        await model.reload()
        // Its two minutes ran out.
        demo.backend.payments[0].status = .declined

        await model.poll()

        #expect(model.confirmation == nil)
        #expect(model.done == nil)
        #expect(model.payments == listed)
    }

    // MARK: c08 step-up, c09

    @Test func approvingPaysAndOpensPaymentDone() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let model = makeModel()
        await model.reload()

        await model.answer(approve: true)

        let paid = try listedPayment(waitingID)
        #expect(paid.status == .paid)
        #expect(model.confirmation == nil)
        #expect(model.done == paid)
        #expect(model.payments == listed)

        // "Done" goes back to the history, and the answered payment does not ask again.
        model.closeDone()
        await model.poll()
        #expect(model.done == nil)
        #expect(model.confirmation == nil)
    }

    @Test func rejectingDeclinesAndReturnsToTheHistory() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let model = makeModel()
        await model.reload()

        await model.answer(approve: false)

        #expect(try listedPayment(waitingID).status == .declined)
        #expect(model.confirmation == nil)
        #expect(model.done == nil)
        #expect(model.payments == listed)
    }

    @Test func aFailedAnswerStaysOnTheSheetAndCanBeSentAgain() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        demo.apply(scenario: "customerHome.confirmFails")
        let model = makeModel()
        await model.reload()

        await model.answer(approve: true)
        #expect(model.confirmation == Confirmation(payment: try listedPayment(waitingID), error: down))
        #expect(model.done == nil)

        demo.backend.failures = [:]
        await model.answer(approve: true)
        #expect(model.confirmation == nil)
        #expect(model.done == (try listedPayment(waitingID)))
    }

    @Test func anApprovalCanBeFollowedByTheBanksCheck() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        let orderID = "demo-3ds-\(waitingID)"
        let model = makeModel(api: ScriptedConfirm(backend: demo.backend) { payment in
            payment.confirmationReason = .threeDs
            payment.jccOrderID = orderID
        })
        await model.reload()

        await model.answer(approve: true)
        // The same sheet, now with the bank's question.
        let waitsForBank = try listedPayment(waitingID)
        #expect(waitsForBank.confirmationReason == .threeDs)
        #expect(model.confirmation == Confirmation(payment: waitsForBank))
        #expect(model.done == nil)

        await model.passThreeDSecure()
        #expect(demo.jcc.openedOrders == [orderID])
        #expect(model.confirmation == nil)
        #expect(model.done == (try listedPayment(waitingID)))
    }

    @Test func aCardPaymentThatDoesNotEndGivesUpWithoutAskingTwice() async throws {
        demo.apply(scenario: "customerHome.waitingStepUp")
        // The backend took the approval and keeps reporting the payment as waiting.
        let model = makeModel(api: ScriptedConfirm(backend: demo.backend) { _ in })
        await model.reload()
        let waiting = try listedPayment(waitingID)

        await model.answer(approve: true)
        #expect(model.confirmation == Confirmation(payment: waiting, error: .timedOut))

        model.dismissConfirmation()
        await model.poll()
        #expect(model.confirmation == nil)
    }

    // MARK: c08 3-D Secure

    @Test func passingTheBanksCheckPaysAndOpensPaymentDone() async throws {
        demo.apply(scenario: "customerHome.waitingThreeDS")
        let model = makeModel()
        await model.reload()
        #expect(model.confirmation == Confirmation(payment: try listedPayment(waitingID)))

        await model.passThreeDSecure()

        let paid = try listedPayment(waitingID)
        #expect(paid.status == .paid)
        #expect(demo.jcc.openedOrders == ["demo-3ds-\(waitingID)"])
        #expect(model.confirmation == nil)
        #expect(model.done == paid)
        #expect(model.payments == listed)
    }

    @Test func failingTheBanksCheckDeclinesAndReturnsToTheHistory() async throws {
        demo.apply(scenario: "customerHome.waitingThreeDS")
        demo.apply(scenario: "customerHome.threeDSFails")
        let model = makeModel()
        await model.reload()

        await model.passThreeDSecure()

        #expect(try listedPayment(waitingID).status == .declined)
        #expect(model.confirmation == nil)
        #expect(model.done == nil)
        #expect(model.payments == listed)
    }

    @Test func closingTheBanksScreenKeepsTheRequestOpen() async throws {
        demo.apply(scenario: "customerHome.waitingThreeDS")
        demo.apply(scenario: "customerHome.threeDSCancelled")
        let model = makeModel()
        await model.reload()

        await model.passThreeDSecure()

        #expect(model.confirmation == Confirmation(payment: try listedPayment(waitingID)))
        #expect(model.done == nil)
    }

    // MARK: "..." menu

    @Test(arguments: [CustomerHomeModel.AccountAction.removeCard, .deleteFaceData])
    func anAccountActionTurnsFacePayOffAndLeavesHome(action: CustomerHomeModel.AccountAction) async {
        let model = makeModel()

        await model.perform(action)

        #expect(session.stage == .enrolment)
        #expect(model.failedAction == nil)
    }

    @Test(arguments: [
        (CustomerHomeModel.AccountAction.removeCard, "customerHome.removeCardFails"),
        (.deleteFaceData, "customerHome.deleteFaceDataFails"),
    ])
    func aFailedAccountActionKeepsHomeAndIsOfferedAgain(action: CustomerHomeModel.AccountAction, scenario: String) async {
        demo.apply(scenario: scenario)
        let model = makeModel()

        await model.perform(action)

        #expect(session.stage == .home)
        #expect(session.account == DemoBackend.enrolledAccount)
        #expect(model.failedAction == action)
    }
}

/// The demo backend, except that ConfirmPayment does `onConfirm` to the payment instead of deciding
/// it: for the answers the demo backend has no knob for.
@MainActor
private final class ScriptedConfirm: CustomerAPI {
    private let backend: DemoBackend
    private let onConfirm: (inout DemoPayment) -> Void

    init(backend: DemoBackend, onConfirm: @escaping (inout DemoPayment) -> Void) {
        self.backend = backend
        self.onConfirm = onConfirm
    }

    func confirmPayment(id: String, approve: Bool) async throws(APIError) -> CustomerPayment {
        if let index = backend.payments.firstIndex(where: { $0.id == id }) { onConfirm(&backend.payments[index]) }
        return try await backend.payment(id: id)
    }

    func account() async throws(APIError) -> Account { try await backend.account() }
    func giveConsent(textVersion: String) async throws(APIError) { try await backend.giveConsent(textVersion: textVersion) }
    func submitIDDocument(mrz: String, image: Data) async throws(APIError) -> StepStatus { try await backend.submitIDDocument(mrz: mrz, image: image) }
    func submitSelfie(frames: [Data]) async throws(APIError) -> StepStatus { try await backend.submitSelfie(frames: frames) }
    func startCardLink() async throws(APIError) -> String { try await backend.startCardLink() }
    func removeCard() async throws(APIError) { try await backend.removeCard() }
    func deleteFaceData() async throws(APIError) { try await backend.deleteFaceData() }
    func payments(pageToken: String) async throws(APIError) -> Page<CustomerPayment> { try await backend.payments(pageToken: pageToken) }
    func payment(id: String) async throws(APIError) -> CustomerPayment { try await backend.payment(id: id) }
}
