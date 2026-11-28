import MatiaPayAPI
import Testing

@testable import MatiaPay

@MainActor
@Suite struct CustomerSessionTests {
    private func makeSession(_ prepare: (DemoBackend) -> Void = { _ in }) -> (CustomerSession, DemoBackend) {
        let demo = Demo()
        demo.backend.delay = .zero
        prepare(demo.backend)
        return (CustomerSession(api: demo.backend), demo.backend)
    }

    @Test func aFreshAccountStartsInEnrolment() async {
        let (session, _) = makeSession()

        await session.load()

        #expect(session.stage == .enrolment)
    }

    @Test func anEnrolledAccountStartsAtHome() async {
        let (session, _) = makeSession { $0.account = DemoBackend.enrolledAccount }

        await session.load()

        #expect(session.stage == .home)
        #expect(session.account == DemoBackend.enrolledAccount)
    }

    @Test func aFailedLoadCanBeRetried() async {
        let (session, backend) = makeSession { $0.failures[.account] = .unavailable("down") }

        await session.load()
        #expect(session.stage == .failed(.unavailable("down")))

        backend.failures = [:]
        await session.load()
        #expect(session.stage == .enrolment)
    }

    @Test func removingTheCardSendsHomeBackToEnrolment() async throws {
        let (session, backend) = makeSession { $0.account = DemoBackend.enrolledAccount }
        await session.load()

        try await backend.removeCard()
        await session.accountChanged()

        #expect(session.stage == .enrolment)
        #expect(!session.account.hasCard)
    }

    @Test func leavingFacePayReadyEntersHome() async {
        let (session, _) = makeSession()
        await session.load()

        session.enterHome()

        #expect(session.stage == .home)
    }
}

@MainActor
@Suite struct DemoBackendTests {
    private func makeBackend() -> DemoBackend {
        let backend = Demo().backend
        backend.delay = .zero
        return backend
    }

    @Test func enrolmentStepsMustComeInOrder() async throws {
        let backend = makeBackend()

        await #expect(throws: APIError.notAllowedNow("give consent first")) {
            try await backend.submitIDDocument(mrz: "x", image: .init([1]))
        }

        try await backend.giveConsent(textVersion: "v")
        #expect(try await backend.submitIDDocument(mrz: "x", image: .init([1])) == .accepted)
        #expect(try await backend.submitSelfie(frames: [.init([1]), .init([2])]) == .accepted)
        _ = try await backend.startCardLink()
        #expect(try await !backend.account().hasCard)
        backend.finishCardForm()
        #expect(try await backend.account() == DemoBackend.enrolledAccount)
    }

    @Test func aStepUpPaymentIsPaidWhenThePayerApproves() async throws {
        let backend = makeBackend()
        backend.account = DemoBackend.enrolledAccount
        backend.evidenceOutcome = .stepUp

        let started = try await backend.startPayment(amount: Money(minor: 9900))
        let waiting = try await backend.submitEvidence(paymentID: started.payment.id, evidence: .init())
        #expect(waiting.status == .awaitingConfirmation)

        let listed = try await (backend as any CustomerAPI).payments(pageToken: "").items.first
        #expect(listed?.confirmationReason == .faceStepUp)

        _ = try await backend.confirmPayment(id: started.payment.id, approve: true)
        #expect(try await (backend as any MerchantAPI).payment(id: started.payment.id).status == .paid)
    }

    @Test func onlyAPaidPaymentCanBeRefunded() async throws {
        let backend = makeBackend()

        #expect(try await backend.refund(paymentID: "MP-7Q4K-2291").status == .refunded)
        await #expect(throws: APIError.notAllowedNow("only a paid payment can be refunded")) {
            try await backend.refund(paymentID: "MP-7Q4K-2289")
        }
    }

    @Test func listsArePaged() async throws {
        let backend = makeBackend()
        backend.pageSize = 4

        let first = try await (backend as any MerchantAPI).payments(pageToken: "")
        let second = try await (backend as any MerchantAPI).payments(pageToken: first.nextPageToken)

        #expect(first.items.count == 4)
        #expect(second.items.count == 2)
        #expect(second.nextPageToken.isEmpty)
    }
}
