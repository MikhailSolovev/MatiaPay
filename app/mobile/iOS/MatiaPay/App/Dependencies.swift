import CaptureCore
import CaptureKit
import CoreGraphics
import Foundation
import MatiaPayAPI

/// Everything outside the app that a screen can reach. Screens get it from `AppEnvironment`.
struct Dependencies: Sendable {
    var merchant: any MerchantAPI
    var customer: any CustomerAPI
    var capture: CaptureService
    var jcc: any JCCScreens
}

/// The camera work of the three camera screens. On a phone it is `CaptureFlows` over `LiveCamera`;
/// the simulator has no camera, so there and in tests it is scripted (`DemoCapture`).
struct CaptureService: Sendable {
    typealias GateState = @Sendable (GestureGate.State) async -> Void
    /// What the person is asked to do, `HeadTurnCheck.progress`, the framing.
    typealias SelfieStep = @Sendable (HeadTurnCheck.Step, Double, FaceFraming) async -> Void
    /// 0...1: how far reading the zone got in the last frame.
    typealias ScanProgress = @Sendable (Double) async -> Void

    /// A camera of the kind a screen needs. Give it to `CameraScreen`, which starts and stops it.
    var source: @Sendable (LiveCamera.Kind) -> any FrameSource
    /// m03: waits for the asked sign next to one face. nil when the task is cancelled.
    var paymentEvidence: @Sendable (any FrameSource, HandGesture, @escaping GateState) async throws -> PaymentCaptureOutcome?
    /// c05: the head-turn check; 2-3 JPEGs. nil when the task is cancelled.
    var selfie: @Sendable (any FrameSource, HeadTurnCheck.Side, @escaping SelfieStep) async throws -> [Data]?
    /// c03: the machine-readable zone and the picture it was read from. nil when the task is cancelled.
    var document: @Sendable (any FrameSource, CGRect?, @escaping ScanProgress) async throws -> DocumentScan?
}

extension CaptureService {
    static let live = CaptureService(
        source: { LiveCamera($0) },
        paymentEvidence: { source, expected, onState in
            try await CaptureFlows.paymentEvidence(from: source, expected: expected, onState: onState)
        },
        selfie: { source, side, onStep in
            try await CaptureFlows.selfie(from: source, side: side, onStep: onStep)
        },
        document: { source, region, onProgress in
            try await CaptureFlows.document(from: source, region: region, onProgress: onProgress)
        }
    )
}

extension HandGesture {
    /// The sign the backend asked for; nil for a value this app version does not know.
    init?(_ gesture: WireGesture) {
        self.init(rawValue: gesture.rawValue)
    }

    var wire: WireGesture { WireGesture(rawValue: rawValue) ?? .unspecified }
}

extension PaymentCapture {
    /// The evidence message of SubmitPaymentEvidence: 2-3 JPEGs, the first one with the depth map.
    var evidence: PaymentEvidence {
        .with {
            $0.frames = frames.map { frame in
                .with {
                    $0.jpeg = frame.jpeg
                    if let depth = frame.depth {
                        $0.depth = .with {
                            $0.width = UInt32(depth.width)
                            $0.height = UInt32(depth.height)
                            $0.data = depth.data
                        }
                    }
                }
            }
            $0.gesture = gesture.wire
            $0.gestureScore = gestureScore
        }
    }
}
