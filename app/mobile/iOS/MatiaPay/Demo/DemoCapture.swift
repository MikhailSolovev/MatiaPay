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
            source: { [self] kind in
                let picture = kind == .document ? DemoPictures.document : DemoPictures.person
                // The picture is drawn in code, so this cannot fail.
                return try! ReplayFrameSource(pictures: [(picture, .syntheticFace())], accessGranted: script.cameraAccess)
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
                    await onStep(step, Double(step.rawValue) / 3, .good)
                    try await Task.sleep(for: script.stepDelay)
                }
                guard script.selfieCompletes else {
                    try await Task.sleep(for: .seconds(3600))
                    return nil
                }
                return [DemoPictures.personJPEG, DemoPictures.personJPEG]
            },
            document: { [self] _, _, onProgress in
                let script = script
                guard script.documentIsRead else {
                    try await Task.sleep(for: .seconds(3600))
                    return nil
                }
                // The zone is seen, then it reads.
                for progress in [1.0 / 3, 2.0 / 3] {
                    try await Task.sleep(for: script.stepDelay)
                    await onProgress(progress)
                }
                return DocumentScan(mrz: DemoPictures.specimenMRZ, image: DemoPictures.personJPEG)
            }
        )
    }
}

/// Pictures drawn in code: a grey silhouette and a blank specimen, never a real face or document (design rules).
/// 720 x 1280 like a portrait camera frame; CoreGraphics has its origin at the bottom left.
enum DemoPictures {
    /// Head and shoulders where the screens draw their face oval.
    static let person = picture { context in
        context.setFillColor(CGColor(red: 0.62, green: 0.64, blue: 0.66, alpha: 1))
        context.fillEllipse(in: CGRect(x: 289, y: 773, width: 142, height: 142))
        context.fillEllipse(in: CGRect(x: 210, y: 453, width: 300, height: 300))
    }

    /// A blank card where c03 draws its frame: a photo box, three lines and the machine-readable zone.
    static let document = picture { context in
        context.setFillColor(CGColor(red: 0.93, green: 0.90, blue: 0.85, alpha: 1))
        context.addPath(CGPath(roundedRect: CGRect(x: 140, y: 577, width: 440, height: 280), cornerWidth: 18, cornerHeight: 18, transform: nil))
        context.fillPath()
        context.setFillColor(CGColor(red: 0.62, green: 0.64, blue: 0.66, alpha: 1))
        context.fill(CGRect(x: 165, y: 687, width: 100, height: 130))
        context.setFillColor(CGColor(red: 0.35, green: 0.36, blue: 0.38, alpha: 1))
        for (y, width) in [(797, 190), (762, 140), (727, 165)] {
            context.fill(CGRect(x: 290, y: y, width: width, height: 10))
        }
        context.fill([CGRect(x: 165, y: 632, width: 390, height: 8), CGRect(x: 165, y: 609, width: 390, height: 8)])
    }

    private static func picture(_ draw: (CGContext) -> Void) -> CGImage {
        let (width, height) = (720, 1280)
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.11, green: 0.12, blue: 0.13, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(context)
        return context.makeImage()!
    }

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
