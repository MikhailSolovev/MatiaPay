import CaptureCore
import CaptureKit
import CoreGraphics
import Foundation
import MatiaPayAPI
import Observation

/// The three opt-ins of c02. The backend takes consent only for all three together.
enum EnrolmentConsent: String, CaseIterable, Identifiable, Sendable {
    case faceData, governmentID, enrolmentPhoto

    var id: String { rawValue }
}

/// The enrolment flow c01-c07: which screen is on, what is in flight and what failed.
/// The backend decides the order of the steps; after every step the account is read again
/// and `route(for:)` picks the screen.
@MainActor
@Observable
final class EnrolmentModel {
    enum Step: Equatable, Sendable {
        /// c01
        case welcome
        /// c02
        case consent
        /// c03
        case idScan
        case idRejected
        case idInReview
        /// c05
        case selfie
        case selfieRejected
        case faceInReview
        /// c03 or c05 without camera access.
        case cameraDenied
        /// c06
        case linkCard
        /// c07
        case ready
    }

    enum Alert: Equatable, Sendable {
        case failed(APIError)
        /// The card form closed and the card did not show up in the account in time.
        case cardNotConfirmed(bankMessage: String?)

        var title: String {
            switch self {
            case .failed(let error): error.title
            case .cardNotConfirmed: "We couldn't confirm your card"
            }
        }

        var message: String {
            switch self {
            case .failed(let error): error.advice
            case .cardNotConfirmed(let bankMessage):
                bankMessage.flatMap { $0.isEmpty ? nil : $0 } ?? "No money was taken. Try adding the card again."
            }
        }
    }

    /// Changed whenever any consent text on c02 changes.
    static let consentTextVersion = "2026-11-28"

    /// A camera screen that comes back starts from nothing: no ring of the capture before it.
    private(set) var step: Step {
        didSet { if step != oldValue { (captureProgress, selfieStep, faceFraming) = (0, .lookStraight, .good) } }
    }
    /// A call is in flight: buttons show a spinner, the camera screens say "Checking…".
    private(set) var isBusy = false
    /// c06 after the card form closed, until the card shows up or the wait is over.
    private(set) var isWaitingForCard = false
    private(set) var alert: Alert?
    /// c05: what the head-turn check asks for now.
    private(set) var selfieStep = HeadTurnCheck.Step.lookStraight
    private(set) var faceFraming = FaceFraming.good
    /// c03 and c05: how far the capture on the screen got, 0...1. The box of c03 and the ticks of c05 show it.
    private(set) var captureProgress = 0.0
    /// The camera screens start their capture again when this changes.
    private(set) var captureRound = 0

    private let session: CustomerSession
    private let api: any CustomerAPI
    private let capture: CaptureService
    private let jcc: any JCCScreens
    private let pollInterval: Duration
    private let pollAttempts: Int
    /// What "Try again" on the alert repeats. Holds the ID picture or the selfie frames of a failed
    /// upload: biometric data, in memory only, dropped as soon as the call is through or given up.
    private var lastAction: Action?

    private enum Action {
        case getStarted, giveConsent, capture, document(DocumentScan), selfie([Data]), addCard, checkAgain, deleteFaceData
    }

    /// - Parameter pollAttempts: GetAccount calls after the card form closed; with 2 s between them about a minute.
    init(session: CustomerSession, dependencies: Dependencies, pollInterval: Duration = .seconds(2), pollAttempts: Int = 30) {
        self.session = session
        api = dependencies.customer
        capture = dependencies.capture
        jcc = dependencies.jcc
        self.pollInterval = pollInterval
        self.pollAttempts = pollAttempts
        step = Self.route(for: session.account)
    }

    var account: Account { session.account }

    /// The first step the backend accepts next. The order matters: it refuses the ID document and
    /// the selfie while the face is in review or accepted.
    static func route(for account: Account) -> Step {
        guard account.consentGiven else { return .welcome }
        if account.face == .inReview { return .faceInReview }
        if account.idDocument == .accepted, account.face == .accepted { return account.hasCard ? .ready : .linkCard }
        switch account.idDocument {
        case .accepted: return .selfie
        case .inReview: return .idInReview
        default: return .idScan
        }
    }

    // MARK: Buttons

    /// c01 "Get started".
    func getStarted() async {
        await run(.getStarted) { () async throws(APIError) in
            try await self.resume()
            if self.step == .welcome { self.step = .consent }
        }
    }

    /// c02 "Continue". Nothing is sent unless every item is on: consent is never assumed.
    func giveConsent(to given: Set<EnrolmentConsent>) async {
        guard given == Set(EnrolmentConsent.allCases) else { return }
        await run(.giveConsent) { () async throws(APIError) in
            try await self.api.giveConsent(textVersion: Self.consentTextVersion)
            self.lastAction = .checkAgain
            try await self.resume()
        }
    }

    /// Every x and back: a finished step cannot be shown again, so they all lead to c01,
    /// and "Get started" resumes at the first unfinished step.
    func close() {
        guard !isBusy else { return }
        step = .welcome
    }

    /// "Try again" on a rejected document, "Scan another document", "Scan ID again".
    func scanIDAgain() {
        guard !isBusy else { return }
        step = .idScan
    }

    /// "Try again" on a rejected selfie.
    func takeSelfieAgain() {
        guard !isBusy else { return }
        step = .selfie
    }

    /// "Check again" on the in-review screens.
    func checkAgain() async {
        await run(.checkAgain) { () async throws(APIError) in try await self.resume() }
    }

    /// "Delete my face data" on the face-in-review screen: the only way out of that review.
    func deleteFaceData() async {
        await run(.deleteFaceData) { () async throws(APIError) in
            try await self.api.deleteFaceData()
            self.lastAction = .checkAgain
            try await self.resume()
        }
    }

    /// c06 "Add card": JCC's card form, then the account is asked until the card shows up.
    func addCard() async {
        await run(.addCard) { () async throws(APIError) in
            let orderID = try await self.api.startCardLink()
            let outcome = await self.jcc.addCard(orderID: orderID)
            // A closed form is asked about once: the backend, not the form, knows whether a card was linked.
            guard case .finished(let bankMessage) = outcome else {
                _ = await self.cardShowedUp()
                return
            }
            self.isWaitingForCard = true
            defer { self.isWaitingForCard = false }
            for attempt in 0..<self.pollAttempts {
                if attempt > 0 { try? await Task.sleep(for: self.pollInterval) }
                if Task.isCancelled { return }
                if await self.cardShowedUp() { return }
            }
            self.alert = .cardNotConfirmed(bankMessage: bankMessage)
        }
    }

    /// c07 "Done".
    func done() {
        session.enterHome()
    }

    /// "4111**1111" (JCC's masked number) as c07 shows and reads it. The contract has no brand field:
    /// it comes from the first digit. nil for a number without digits.
    static func cardLabel(maskedNumber: String) -> (shown: String, spoken: String)? {
        let last4 = String(maskedNumber.filter(\.isNumber).suffix(4))
        guard !last4.isEmpty else { return nil }
        let brand: String? = switch maskedNumber.first {
        case "4": "Visa"
        case "5", "2": "Mastercard"
        default: nil
        }
        guard let brand else { return ("•••• \(last4)", "Card ending in \(last4)") }
        return ("\(brand) •••• \(last4)", "\(brand) ending in \(last4)")
    }

    // MARK: Camera screens

    /// Asks for the camera the first time. A no, now or earlier, leads to "Allow camera access".
    @discardableResult
    func checkCameraAccess(_ source: any FrameSource) async -> Bool {
        if await source.requestAccess() { return true }
        if !Task.isCancelled { step = .cameraDenied }
        return false
    }

    /// c03: reads the machine-readable zone and sends it with the picture it was read from.
    func scanDocument(from source: any FrameSource, region: CGRect?) async {
        guard await checkCameraAccess(source) else { return }
        captureProgress = 0
        do {
            let scan = try await capture.document(source, region) { [weak self] progress in await self?.captureMoved(to: progress) }
            guard let scan else { return }
            captureProgress = 1
            await submit(document: scan)
        } catch {
            captureFailed(error)
        }
    }

    /// c05: the head-turn check, then the 2-3 frames are sent.
    func takeSelfie(from source: any FrameSource) async {
        guard await checkCameraAccess(source) else { return }
        (captureProgress, selfieStep, faceFraming) = (0, .lookStraight, .good)
        do {
            let frames = try await capture.selfie(source, .left) { [weak self] step, progress, framing in
                await self?.selfieMoved(to: step, progress: progress, framing: framing)
            }
            guard let frames else { return }
            await submit(selfie: frames)
        } catch {
            captureFailed(error)
        }
    }

    // MARK: Alert

    /// The alert left the screen; one of its two buttons follows.
    func hideAlert() {
        alert = nil
    }

    /// "Try again" on the alert: the same call again, with the same pictures.
    func retry() async {
        guard let action = lastAction else {
            alert = nil
            return
        }
        alert = nil
        switch action {
        case .getStarted: await getStarted()
        case .giveConsent: await giveConsent(to: Set(EnrolmentConsent.allCases))
        case .capture: dismissAlert()
        case .document(let scan): await submit(document: scan)
        case .selfie(let frames): await submit(selfie: frames)
        case .addCard: await addCard()
        case .checkAgain: await checkAgain()
        case .deleteFaceData: await deleteFaceData()
        }
    }

    /// "Cancel" on the alert. On a camera screen the capture starts over, so the screen never sits idle.
    func dismissAlert() {
        alert = nil
        lastAction = nil
        if step == .idScan || step == .selfie { captureRound += 1 }
    }

    // MARK: Private

    private func submit(document scan: DocumentScan) async {
        await run(.document(scan)) { () async throws(APIError) in
            let status = try await self.api.submitIDDocument(mrz: scan.mrz.wireString, image: scan.image)
            self.lastAction = .checkAgain
            switch status {
            case .accepted: try await self.resume()
            case .inReview: self.step = .idInReview
            default: self.step = .idRejected
            }
        }
    }

    private func submit(selfie frames: [Data]) async {
        await run(.selfie(frames)) { () async throws(APIError) in
            let status = try await self.api.submitSelfie(frames: frames)
            self.lastAction = .checkAgain
            switch status {
            case .accepted: try await self.resume()
            case .inReview: self.step = .faceInReview
            default: self.step = .selfieRejected
            }
        }
    }

    /// One call at a time. A failure becomes the alert, and `action` is what its "Try again" repeats.
    private func run(_ action: Action, _ body: () async throws(APIError) -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        alert = nil
        lastAction = action
        defer { isBusy = false }
        do {
            do {
                try await body()
            } catch .notAllowedNow {
                // "Wrong step": never shown, the account says what comes next.
                lastAction = .checkAgain
                try await resume()
            }
            if alert == nil { lastAction = nil }
        } catch .cancelled {
            lastAction = nil
        } catch {
            alert = .failed(error)
        }
    }

    private func resume() async throws(APIError) {
        step = Self.route(for: try await session.refresh())
    }

    /// A failed poll is not an error (the backend asks JCC on every call): it counts as "no card yet".
    private func cardShowedUp() async -> Bool {
        guard let account = try? await session.refresh(), account.hasCard else { return false }
        step = Self.route(for: account)
        return true
    }

    private func selfieMoved(to step: HeadTurnCheck.Step, progress: Double, framing: FaceFraming) {
        (selfieStep, captureProgress, faceFraming) = (step, progress, framing)
    }

    private func captureMoved(to progress: Double) {
        captureProgress = progress
    }

    private func captureFailed(_ error: any Error) {
        let error = APIError(error)
        guard error != .cancelled else { return }
        lastAction = .capture
        alert = .failed(error)
    }
}
