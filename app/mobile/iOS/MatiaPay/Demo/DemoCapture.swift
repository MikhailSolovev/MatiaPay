#if DEBUG
import CaptureCore
import CaptureFixtures
import CaptureKit
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// The camera of the simulator, previews and UI tests: a still picture and scripted results.
final class DemoCapture: Sendable {
    enum PaymentScript: Equatable, Sendable {
        /// The asked sign is seen and the evidence comes back.
        case captured
        /// Another sign is seen.
        case wrongGesture
        /// Nobody shows up: the capture runs until it is cancelled.
        case never
    }

    struct Script: Sendable {
        var payment = PaymentScript.captured
        /// False: the head-turn check never completes.
        var selfieCompletes = true
        /// False: no machine-readable zone is ever read.
        var documentIsRead = true
        /// False plays "camera access denied".
        var cameraAccess = true
        /// The pause between two steps of a capture.
        var stepDelay = Duration.milliseconds(500)
    }

    private let state = Mutex(Script())

    var script: Script {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    var service: CaptureService {
        CaptureService(
            source: { [self] _ in
                // The picture is drawn in code, so this cannot fail.
                try! ReplayFrameSource(pictures: [(DemoPictures.person, .syntheticFace())], accessGranted: script.cameraAccess)
            },
            paymentEvidence: { [self] _, expected, onState in
                let script = script
                for state in [GestureGate.State.waitingForFace(.noFace), .waitingForGesture] {
                    await onState(state)
                    try await Task.sleep(for: script.stepDelay)
                }
                switch script.payment {
                case .never:
                    try await Task.sleep(for: .seconds(3600))
                    return nil
                case .wrongGesture:
                    return .wrongGesture(HandGesture.allCases.first { $0 != expected } ?? expected)
                case .captured:
                    await onState(.holding(progress: 0.6))
                    try await Task.sleep(for: script.stepDelay)
                    await onState(.accepted(score: 0.93))
                    let frames = [EncodedFrame(jpeg: DemoPictures.personJPEG, depth: .syntheticFace()), EncodedFrame(jpeg: DemoPictures.personJPEG)]
                    return .captured(PaymentCapture(frames: frames, gesture: expected, gestureScore: 0.93))
                }
            },
            selfie: { [self] _, _, onStep in
                let script = script
                let steps: [HeadTurnCheck.Step] = script.selfieCompletes ? [.lookStraight, .turn, .lookStraightAgain, .done] : [.lookStraight]
                for step in steps {
                    await onStep(step, .good)
                    try await Task.sleep(for: script.stepDelay)
                }
                guard script.selfieCompletes else {
                    try await Task.sleep(for: .seconds(3600))
                    return nil
                }
                return [DemoPictures.personJPEG, DemoPictures.personJPEG]
            },
            document: { [self] _, _ in
                let script = script
                try await Task.sleep(for: script.stepDelay * 2)
                guard script.documentIsRead else {
                    try await Task.sleep(for: .seconds(3600))
                    return nil
                }
                return DocumentScan(mrz: DemoPictures.specimenMRZ, image: DemoPictures.personJPEG)
            }
        )
    }
}

/// Pictures drawn in code: a grey silhouette, never a real face (design rules).
enum DemoPictures {
    static let person: CGImage = {
        let (width, height) = (720, 1280)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.11, green: 0.12, blue: 0.13, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.42, green: 0.45, blue: 0.48, alpha: 1))
        // Head and shoulders; CoreGraphics has its origin at the bottom left.
        context.fillEllipse(in: CGRect(x: 230, y: 640, width: 260, height: 330))
        context.fillEllipse(in: CGRect(x: 80, y: -160, width: 560, height: 760))
        return context.makeImage()!
    }()

    static let personJPEG: Data = {
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, person, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }()

    /// ICAO Doc 9303's specimen passport of "Utopia".
    static let specimenMRZ = MRZReader.read([
        "P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<",
        "L898902C36UTO7408122F1204159ZE184226B<<<<<10",
    ])!
}
#endif
