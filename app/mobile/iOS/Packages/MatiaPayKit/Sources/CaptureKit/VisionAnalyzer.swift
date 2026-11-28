import CaptureCore
import CoreGraphics
import Foundation
import Vision

/// What Vision found in one frame, in the types the pure logic of CaptureCore takes.
public struct FrameAnalysis: Sendable, Equatable {
  public var imageSize: CGSize
  public var faces: [FaceReading]
  public var hands: [HandPose]

  public init(imageSize: CGSize, faces: [FaceReading] = [], hands: [HandPose] = []) {
    self.imageSize = imageSize
    self.faces = faces
    self.hands = hands
  }
}

/// Apple Vision on a frame, with the Swift-native requests (iOS 18+): they are Sendable structs with an
/// async `perform`, and their observations are Sendable too, so nothing has to be confined to a queue.
public enum VisionAnalyzer {
  /// Faces (box, pose, capture quality) and, when asked, hands.
  public static func analyze(_ frame: CameraFrame, hands wantsHands: Bool) async throws -> FrameAnalysis {
    let size = frame.size
    // The handler is Sendable; the pixel buffer never leaves this closure.
    let handler = frame.image.withUnsafeBuffer { ImageRequestHandler($0) }

    let found = try await handler.perform(DetectFaceRectanglesRequest())
    var quality = DetectFaceCaptureQualityRequest()
    quality.inputFaceObservations = found
    let faces = try await handler.perform(quality).map { face in
      FaceReading(
        box: face.boundingBox.toImageCoordinates(size, origin: .lowerLeft),
        yaw: face.yaw.converted(to: .degrees).value,
        pitch: face.pitch.converted(to: .degrees).value,
        roll: face.roll.converted(to: .degrees).value,
        quality: Double(face.captureQuality?.score ?? 0)
      )
    }

    var hands: [HandPose] = []
    if wantsHands {
      var request = DetectHumanHandPoseRequest()
      request.maximumHandCount = 2
      hands = try await handler.perform(request).map { handPose($0, in: size) }
    }
    return FrameAnalysis(imageSize: size, faces: faces, hands: hands)
  }

  /// Vision's hand as CaptureCore's: pixels with the origin bottom-left, the weakest joint's confidence.
  static func handPose(_ hand: HumanHandPoseObservation, in size: CGSize) -> HandPose {
    var joints: [HandJoint: CGPoint] = [:]
    var confidence = 1.0
    for (name, joint) in hand.allJoints() {
      guard let ours = jointNames[name] else { continue }
      joints[ours] = joint.location.toImageCoordinates(size, origin: .lowerLeft)
      confidence = min(confidence, Double(joint.confidence))
    }
    return HandPose(joints: joints, confidence: joints.count == HandJoint.allCases.count ? confidence : 0)
  }

  static let jointNames: [HumanHandPoseObservation.JointName: HandJoint] = [
    .wrist: .wrist,
    .thumbCMC: .thumbCMC, .thumbMP: .thumbMP, .thumbIP: .thumbIP, .thumbTip: .thumbTip,
    .indexMCP: .indexMCP, .indexPIP: .indexPIP, .indexDIP: .indexDIP, .indexTip: .indexTip,
    .middleMCP: .middleMCP, .middlePIP: .middlePIP, .middleDIP: .middleDIP, .middleTip: .middleTip,
    .ringMCP: .ringMCP, .ringPIP: .ringPIP, .ringDIP: .ringDIP, .ringTip: .ringTip,
    .littleMCP: .littleMCP, .littlePIP: .littlePIP, .littleDIP: .littleDIP, .littleTip: .littleTip,
  ]

  /// The text lines of the frame, top to bottom, read the way a machine-readable zone needs it.
  /// - Parameter region: where to look, 0..1 with the origin top-left (`AspectFill.imageRegion`); nil for the whole frame.
  public static func textLines(_ frame: CameraFrame, region: CGRect? = nil) async throws -> [String] {
    let handler = frame.image.withUnsafeBuffer { ImageRequestHandler($0) }
    return try await handler.perform(mrzTextRequest(region: region))
      .sorted { $0.boundingBox.cgRect.midY > $1.boundingBox.cgRect.midY } // origin bottom-left: higher y is further up
      .compactMap { $0.topCandidates(1).first?.string }
  }

  static func mrzTextRequest(region: CGRect?) -> RecognizeTextRequest {
    var request = RecognizeTextRequest()
    request.recognitionLevel = .accurate
    // The zone is not language: correction would "fix" L898902C3 into words. (Custom words only work with correction on.)
    request.usesLanguageCorrection = false
    request.automaticallyDetectsLanguage = false
    request.recognitionLanguages = [Locale.Language(identifier: "en-US")]
    // A zone character is about 1% of the frame height: far below the default cut-off.
    request.minimumTextHeightFraction = 0.005
    if let region {
      request.regionOfInterest = NormalizedRect(normalizedRect: region).verticallyFlipped()
    }
    return request
  }
}
