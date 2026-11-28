#if DEBUG
import MatiaPayAPI
import SwiftProtobuf

/// The demo states of this feature for UI tests and previews, picked with "-uiTestScenario <name>".
/// The "at…" names say where the account stands; the others say how the next step ends. Join them
/// with ",": "enrolment.atIDScan,enrolment.idRejected".
@MainActor
enum EnrolmentScenarios {
    static func apply(_ scenario: String, to demo: Demo) {
        switch scenario {
        // Where the account stands.
        case "enrolment.atIDScan":
            demo.backend.account = .with { $0.consentGiven = true }
        case "enrolment.atSelfie":
            demo.backend.account = .with {
                $0.consentGiven = true
                $0.idDocument = .accepted
            }
        case "enrolment.atCard":
            demo.backend.account = .with {
                $0.consentGiven = true
                $0.idDocument = .accepted
                $0.face = .accepted
            }
        case "enrolment.idInReview":
            demo.backend.account = .with {
                $0.consentGiven = true
                $0.idDocument = .inReview
            }
            demo.backend.idDocumentResult = .inReview
        case "enrolment.faceInReview":
            demo.backend.account = .with {
                $0.consentGiven = true
                $0.idDocument = .accepted
                $0.face = .inReview
            }
            demo.backend.selfieResult = .inReview

        // How the next step ends.
        case "enrolment.consentFails":
            demo.backend.failures[.giveConsent] = .unavailable("connection refused")
        case "enrolment.idRejected":
            demo.backend.idDocumentResult = .rejected
        case "enrolment.selfieRejected":
            demo.backend.selfieResult = .rejected
        case "enrolment.cardLinkFails":
            // What the real backend answers today: JCC's sandbox refuses to store a card.
            demo.backend.failures[.startCardLink] = .server(code: "internal", message: "internal error")
        case "enrolment.cardFormCancelled":
            demo.jcc.addCardOutcome = .cancelled
            // A form closed before anything was sent links no card.
            demo.backend.accountCallsUntilCardShows = .max
        case "enrolment.cameraDenied":
            demo.capture.script.cameraAccess = false
        // The camera screens stay on: nothing is read, the check never completes.
        case "enrolment.documentNotRead":
            demo.capture.script.documentIsRead = false
        case "enrolment.selfieNotCompleted":
            demo.capture.script.selfieCompletes = false
        default: break
        }
    }

    /// An account anywhere in enrolment, for the tests of the resume rules.
    static func account(consentGiven: Bool, idDocument: StepStatus, face: StepStatus, hasCard: Bool) -> Account {
        .with {
            $0.consentGiven = consentGiven
            $0.idDocument = idDocument
            $0.face = face
            if hasCard { $0.card = .with { $0.maskedNumber = "4111**1111" } }
        }
    }
}
#endif
