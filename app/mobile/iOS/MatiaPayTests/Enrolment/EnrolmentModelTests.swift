import MatiaPayAPI
import Testing

@testable import MatiaPay

/// The enrolment flow on the demo backend, the scripted camera and the scripted JCC screens.
@MainActor
@Suite struct EnrolmentModelTests {
    private let demo = Demo()
    private let everyConsent = Set(EnrolmentConsent.allCases)

    init() {
        demo.backend.delay = .zero
        demo.capture.script.stepDelay = .zero
    }

    /// The model as `EnrolmentFlowView` makes it: after the first GetAccount of customer mode.
    private func makeModel(_ scenarios: String..., pollAttempts: Int = 3) async -> (model: EnrolmentModel, session: CustomerSession) {
        scenarios.forEach { demo.apply(scenario: $0) }
        let session = CustomerSession(api: demo.backend)
        await session.load()
        let model = EnrolmentModel(
            session: session, dependencies: AppEnvironment(demo: demo).dependencies, pollInterval: .zero, pollAttempts: pollAttempts
        )
        return (model, session)
    }

    private func scanDocument(_ model: EnrolmentModel) async {
        await model.scanDocument(from: demo.capture.service.source(.document), region: nil)
    }

    private func takeSelfie(_ model: EnrolmentModel) async {
        await model.takeSelfie(from: demo.capture.service.source(.face))
    }

    private func count(_ call: DemoBackend.Call) -> Int {
        demo.backend.calls.count(where: { $0 == call })
    }

    // MARK: Resume rules

    @Test func routeFollowsTheAccount() {
        typealias Row = (consent: Bool, id: StepStatus, face: StepStatus, card: Bool, lands: EnrolmentModel.Step)
        let rows: [Row] = [
            // No consent: Welcome, whatever else the account says.
            (false, .notStarted, .notStarted, false, .welcome),
            (false, .accepted, .accepted, true, .welcome),
            // Consent only; with a card after "Delete my face data".
            (true, .notStarted, .notStarted, false, .idScan),
            (true, .notStarted, .notStarted, true, .idScan),
            (true, .unspecified, .unspecified, false, .idScan),
            (true, .rejected, .notStarted, false, .idScan),
            (true, .rejected, .rejected, true, .idScan),
            (true, .inReview, .notStarted, false, .idInReview),
            (true, .inReview, .rejected, true, .idInReview),
            (true, .accepted, .notStarted, false, .selfie),
            (true, .accepted, .rejected, true, .selfie),
            (true, .accepted, .inReview, false, .faceInReview),
            (true, .accepted, .inReview, true, .faceInReview),
            // Also after "Remove card".
            (true, .accepted, .accepted, false, .linkCard),
            (true, .accepted, .accepted, true, .ready),
            // States the backend cannot produce today.
            (true, .notStarted, .accepted, false, .idScan),
            (true, .rejected, .accepted, true, .idScan),
            (true, .inReview, .accepted, false, .idInReview),
            (true, .notStarted, .inReview, true, .faceInReview),
        ]

        for row in rows {
            let account = EnrolmentScenarios.account(consentGiven: row.consent, idDocument: row.id, face: row.face, hasCard: row.card)

            #expect(EnrolmentModel.route(for: account) == row.lands, "\(row)")
        }
    }

    @Test(arguments: [
        ("enrolment.atIDScan", EnrolmentModel.Step.idScan),
        ("enrolment.atSelfie", .selfie),
        ("enrolment.atCard", .linkCard),
        ("enrolment.idInReview", .idInReview),
        ("enrolment.faceInReview", .faceInReview),
    ])
    func resumesWhereTheAccountIs(scenario: String, step: EnrolmentModel.Step) async {
        let (model, _) = await makeModel(scenario)

        #expect(model.step == step)
    }

    @Test func closeLeadsToWelcomeAndGetStartedResumes() async {
        let (model, _) = await makeModel("enrolment.atCard")

        model.close()
        #expect(model.step == .welcome)

        await model.getStarted()
        #expect(model.step == .linkCard)
    }

    // MARK: c01, c02

    @Test func freshAccountWalksFromWelcomeToReady() async {
        let (model, session) = await makeModel()
        #expect(model.step == .welcome)

        await model.getStarted()
        #expect(model.step == .consent)

        await model.giveConsent(to: everyConsent)
        #expect(model.step == .idScan)

        await scanDocument(model)
        #expect(model.step == .selfie)

        await takeSelfie(model)
        #expect(model.step == .linkCard)

        await model.addCard()
        #expect(model.step == .ready)
        #expect(EnrolmentModel.cardLabel(maskedNumber: model.account.card.maskedNumber)?.shown == "Visa •••• 1111")

        model.done()
        #expect(session.stage == .home)
    }

    @Test func getStartedFailureShowsTheAlertAndRetryGoesOn() async {
        let (model, _) = await makeModel()
        demo.backend.failures[.account] = .unavailable("connection refused")

        await model.getStarted()
        #expect(model.step == .welcome)
        #expect(model.alert == .failed(.unavailable("connection refused")))

        demo.backend.failures[.account] = nil
        await model.retry()
        #expect(model.step == .consent)
        #expect(model.alert == nil)
    }

    @Test func consentIsNotSentUnlessAllThreeAreGiven() async {
        let (model, _) = await makeModel()
        await model.getStarted()

        await model.giveConsent(to: [.faceData, .governmentID])

        #expect(model.step == .consent)
        #expect(count(.giveConsent) == 0)
    }

    @Test func consentFailureKeepsTheScreenAndCancelClearsTheAlert() async {
        let (model, _) = await makeModel("enrolment.consentFails")
        await model.getStarted()

        await model.giveConsent(to: everyConsent)
        #expect(model.step == .consent)
        #expect(model.alert == .failed(.unavailable("connection refused")))

        model.dismissAlert()
        #expect(model.alert == nil)
        #expect(model.step == .consent)
    }

    // MARK: c03

    @Test func rejectedDocumentCanBeScannedAgain() async {
        let (model, _) = await makeModel("enrolment.atIDScan", "enrolment.idRejected")

        await scanDocument(model)
        #expect(model.step == .idRejected)

        model.scanIDAgain()
        #expect(model.step == .idScan)

        demo.backend.idDocumentResult = .accepted
        await scanDocument(model)
        #expect(model.step == .selfie)
    }

    @Test func documentInReviewWaitsAndAllowsAnotherDocument() async {
        let (model, _) = await makeModel("enrolment.atIDScan")
        demo.backend.idDocumentResult = .inReview

        await scanDocument(model)
        #expect(model.step == .idInReview)

        await model.checkAgain()
        #expect(model.step == .idInReview)

        model.scanIDAgain()
        #expect(model.step == .idScan)
    }

    @Test func failedDocumentUploadIsSentAgainWithoutANewScan() async {
        let (model, _) = await makeModel("enrolment.atIDScan")
        demo.backend.failures[.submitIDDocument] = .timedOut

        await scanDocument(model)
        #expect(model.step == .idScan)
        #expect(model.alert == .failed(.timedOut))

        demo.backend.failures[.submitIDDocument] = nil
        await model.retry()
        #expect(model.step == .selfie)
        #expect(count(.submitIDDocument) == 2)
        #expect(model.captureRound == 0)
    }

    @Test func cancelAfterAFailedUploadStartsTheScanAgain() async {
        let (model, _) = await makeModel("enrolment.atIDScan")
        demo.backend.failures[.submitIDDocument] = .timedOut
        await scanDocument(model)
        // The page was read: the whole guide stays coloured while the upload is tried again or given up.
        #expect(model.captureProgress == 1)

        model.dismissAlert()

        #expect(model.alert == nil)
        #expect(model.step == .idScan)
        #expect(model.captureRound == 1)
    }

    @Test func stepOutOfOrderIsNeverShownAndFollowsTheAccount() async {
        let (model, _) = await makeModel("enrolment.atIDScan")
        // The account moved on elsewhere: the backend refuses the document as "wrong step".
        demo.apply(scenario: "enrolment.atCard")
        demo.backend.failures[.submitIDDocument] = .notAllowedNow("enrolment step out of order: the account shows what comes next")

        await scanDocument(model)

        #expect(model.step == .linkCard)
        #expect(model.alert == nil)
    }

    @Test func cameraDeniedShowsTheNoticeAndNotNowLeadsToWelcome() async {
        let (model, _) = await makeModel("enrolment.atIDScan", "enrolment.cameraDenied")

        await scanDocument(model)
        #expect(model.step == .cameraDenied)
        #expect(count(.submitIDDocument) == 0)

        model.close()
        #expect(model.step == .welcome)
    }

    // MARK: c05

    @Test func rejectedSelfieCanBeTakenAgainOrTheIDScannedAgain() async {
        let (model, _) = await makeModel("enrolment.atSelfie", "enrolment.selfieRejected")

        await takeSelfie(model)
        #expect(model.step == .selfieRejected)

        // The screen comes back as new, not with the full ring of the selfie before.
        model.takeSelfieAgain()
        #expect(model.step == .selfie)
        #expect(model.captureProgress == 0)
        #expect(model.selfieStep == .lookStraight)

        model.scanIDAgain()
        #expect(model.step == .idScan)
    }

    @Test func selfieCheckReportsItsSteps() async {
        let (model, _) = await makeModel("enrolment.atSelfie")
        // The upload fails, so the screen stays and shows where the check ended.
        demo.backend.failures[.submitSelfie] = .timedOut

        await takeSelfie(model)

        #expect(model.step == .selfie)
        #expect(model.selfieStep == .done)
        #expect(model.captureProgress == 1)
        #expect(model.faceFraming == .good)
    }

    @Test func faceInReviewEndsOnlyByDeletingFaceData() async {
        let (model, _) = await makeModel("enrolment.atSelfie")
        demo.backend.selfieResult = .inReview

        await takeSelfie(model)
        #expect(model.step == .faceInReview)

        await model.checkAgain()
        #expect(model.step == .faceInReview)

        await model.deleteFaceData()
        #expect(model.step == .idScan)
    }

    @Test func failedSelfieUploadIsSentAgainWithTheSameFrames() async {
        let (model, _) = await makeModel("enrolment.atSelfie")
        demo.backend.failures[.submitSelfie] = .server(code: "internal", message: "internal error")

        await takeSelfie(model)
        #expect(model.step == .selfie)
        #expect(model.alert == .failed(.server(code: "internal", message: "internal error")))

        demo.backend.failures[.submitSelfie] = nil
        await model.retry()
        #expect(model.step == .linkCard)
        #expect(count(.submitSelfie) == 2)
    }

    @Test func reEnrolmentWithACardSkipsLinkCard() async throws {
        demo.apply(scenario: "enrolled")
        // "Delete my face data" on c10: the ID and the face are gone, the card stays.
        try await demo.backend.deleteFaceData()
        let (model, _) = await makeModel()
        #expect(model.step == .idScan)

        await scanDocument(model)
        await takeSelfie(model)

        #expect(model.step == .ready)
        #expect(count(.startCardLink) == 0)
    }

    // MARK: c06

    @Test func startCardLinkFailureShowsTheAlertAndRetryLinksTheCard() async {
        let (model, _) = await makeModel("enrolment.atCard", "enrolment.cardLinkFails")

        await model.addCard()
        #expect(model.step == .linkCard)
        #expect(model.alert == .failed(.server(code: "internal", message: "internal error")))
        #expect(model.isBusy == false)
        #expect(demo.jcc.openedOrders == [])

        demo.backend.failures[.startCardLink] = nil
        await model.retry()
        #expect(model.step == .ready)
        #expect(demo.jcc.openedOrders == ["demo-card-order"])
    }

    @Test func cancelledCardFormAsksOnceAndStaysWithoutAMessage() async {
        let (model, _) = await makeModel("enrolment.atCard", "enrolment.cardFormCancelled")
        let accountCalls = count(.account)

        await model.addCard()

        #expect(model.step == .linkCard)
        #expect(model.alert == nil)
        #expect(count(.account) == accountCalls + 1)
    }

    @Test func cardShowsUpAfterSeveralPolls() async {
        let (model, _) = await makeModel("enrolment.atCard")
        demo.backend.accountCallsUntilCardShows = 3
        let accountCalls = count(.account)

        await model.addCard()

        #expect(model.step == .ready)
        #expect(count(.account) == accountCalls + 3)
        #expect(model.isWaitingForCard == false)
    }

    @Test func failedPollsCountAsNoCardYet() async {
        let (model, _) = await makeModel("enrolment.atCard")
        // GetAccount fails while JCC cannot be reached: the wait goes on, then gives up.
        demo.backend.failures[.account] = .server(code: "internal", message: "internal error")

        await model.addCard()

        #expect(model.step == .linkCard)
        #expect(model.alert == .cardNotConfirmed(bankMessage: nil))
    }

    @Test func cardThatNeverShowsUpEndsWithARetry() async {
        let (model, _) = await makeModel("enrolment.atCard")
        demo.backend.accountCallsUntilCardShows = 100
        demo.jcc.addCardOutcome = .finished(bankMessage: "Your bank declined the card.")

        await model.addCard()
        #expect(model.step == .linkCard)
        #expect(model.alert == .cardNotConfirmed(bankMessage: "Your bank declined the card."))
        #expect(model.alert?.message == "Your bank declined the card.")
        #expect(model.isBusy == false)
        #expect(model.isWaitingForCard == false)

        // "Try again" starts a new card link; the backend replaces the unfinished order.
        demo.backend.accountCallsUntilCardShows = 1
        await model.retry()
        #expect(model.step == .ready)
        #expect(count(.startCardLink) == 2)
    }

    @Test func cardLinkedAlreadyGoesStraightToReady() async {
        let (model, _) = await makeModel("enrolment.atCard")
        // The card was linked elsewhere: StartCardLink answers "a card is linked already".
        demo.apply(scenario: "enrolled")

        await model.addCard()

        #expect(model.step == .ready)
        #expect(model.alert == nil)
    }

    // MARK: c07

    @Test func cardLabelNamesTheBrandFromTheFirstDigit() {
        #expect(EnrolmentModel.cardLabel(maskedNumber: "411111**1111")?.shown == "Visa •••• 1111")
        #expect(EnrolmentModel.cardLabel(maskedNumber: "411111**1111")?.spoken == "Visa ending in 1111")
        #expect(EnrolmentModel.cardLabel(maskedNumber: "555555**4444")?.shown == "Mastercard •••• 4444")
        #expect(EnrolmentModel.cardLabel(maskedNumber: "222100**0009")?.shown == "Mastercard •••• 0009")
        #expect(EnrolmentModel.cardLabel(maskedNumber: "340000**0009")?.shown == "•••• 0009")
        #expect(EnrolmentModel.cardLabel(maskedNumber: "") == nil)
    }

    @Test func alertTextsAreTheOnesTheCustomerReads() {
        #expect(EnrolmentModel.Alert.cardNotConfirmed(bankMessage: nil).title == "We couldn't confirm your card")
        #expect(EnrolmentModel.Alert.cardNotConfirmed(bankMessage: nil).message == "No money was taken. Try adding the card again.")
        #expect(EnrolmentModel.Alert.cardNotConfirmed(bankMessage: "").message == "No money was taken. Try adding the card again.")
        #expect(EnrolmentModel.Alert.failed(.timedOut).title == "Can't reach MatiaPay")
    }
}
